import Cocoa
import simd
import BTCore
import BTDesign

struct FormPicking {
    let faces:[FormFace]
    let design:VehicleDesign
    let projection:DeckProjection

    func lookup(_ key:FormKey?) -> FormFace? {
        guard let key, var f=faces.first(where:{$0.key.owner==key.owner && $0.key.band==key.band && $0.key.side==key.side}) else {return nil}
        f.key.edge=key.edge
        return f.change == nil ? nil:f
    }

    private func firstSurface(_ pixel:CGPoint) -> (face:FormFace,point:V3)? {
        guard let (origin,direction)=projection.ray(pixel) else {return nil}
        var distance=Float.infinity, nearest:FormFace?
        for f in faces {
            let a=f.points[0]
            for i in 1..<(f.points.count-1) {
                let u=f.points[i]-a,v=f.points[i+1]-a,h=simd_cross(direction,v), det=simd_dot(u,h)
                if abs(det)<0.000001 {continue}
                let s=origin-a, x=simd_dot(s,h)/det
                if x < -0.00001 || x>1.00001 {continue}
                let q=simd_cross(s,u), y=simd_dot(direction,q)/det
                if y < -0.00001 || x+y>1.00001 {continue}
                let t=simd_dot(v,q)/det
                if t<0 || t>=distance {continue}
                if f.key.owner == .hull && f.key.band==2 {
                    let p=origin+direction*t
                    let open=(0..<design.mountCount).contains { i in
                        let r=design[mount:i].ring
                        return hypot(Double(p.x)-r.position,Double(p.z)-r.lateral)<r.diameter/2
                    }
                    if open {continue}
                }
                distance=t; nearest=f
            }
        }
        return nearest.map{($0,origin+direction*distance)}
    }

    func pick(_ pixel:CGPoint,tool:FormTool) -> FormFace? {
        if tool == .face {
            guard let hit=firstSurface(pixel),hit.face.face != nil else {return nil}
            return hit.face
        }
        guard tool == .edge else {return nil}
        var best:FormFace?, bestDistance:CGFloat=8, bestDepth=Float.infinity
        for f in faces {
            for i in f.points.indices where f.edges[i] != nil {
                let a=f.points[i], b=f.points[(i+1)%f.points.count]
                guard let p=projection.screen(a),let q=projection.screen(b) else {continue}
                let dx=q.x-p.x,dy=q.y-p.y, l=dx*dx+dy*dy
                if l<1 {continue}
                let s=min(1,max(0,((pixel.x-p.x)*dx+(pixel.y-p.y)*dy)/l))
                let closest=CGPoint(x:p.x+dx*s,y:p.y+dy*s)
                let dist=hypot(pixel.x-closest.x,pixel.y-closest.y)
                if dist>bestDistance+0.002 {continue}
                let wa=(projection.vp*V4(a,1)).w, wb=(projection.vp*V4(b,1)).w
                let t=Float(s)*wa/((1-Float(s))*wb+Float(s)*wa)
                let visible=a+(b-a)*t, depth=(projection.vp*V4(visible,1)).w
                if let occluder=firstSurface(closest),
                   (projection.vp*V4(occluder.point,1)).w < depth-0.012 {continue}
                if abs(dist-bestDistance)<0.002 && depth>=bestDepth {continue}
                var edge=f;edge.key.edge=i
                best=edge;bestDistance=dist;bestDepth=depth
            }
        }
        return best
    }
}

struct FormDrag {
    let face:FormFace, original:VehicleDesign, start:CGPoint
    let screenAxis:CGVector
    init?(face:FormFace,design:VehicleDesign,start:CGPoint,projection:DeckProjection) {
        guard let rule=face.change,let p=projection.screen(face.center),
              let q=projection.screen(face.center+rule.axis*0.10) else {return nil}
        let dx=(q.x-p.x)*10,dy=(q.y-p.y)*10
        // For an end-on axis, vertical dragging still gives a controllable displacement.
        screenAxis=hypot(dx,dy)>=14 ? .init(dx:dx,dy:dy):.init(dx:0,dy:projection.flipped ? -65:65)
        self.face=face;original=design;self.start=start
    }
    func value(at p:CGPoint,snap:Bool)->Double {
        let a=screenAxis
        let distance=Double(((p.x-start.x)*a.dx+(p.y-start.y)*a.dy)/(a.dx*a.dx+a.dy*a.dy))
        return snap ? (distance*20).rounded()/20:distance
    }
}
