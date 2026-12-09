import Cocoa
import simd
import BTCore
import BTDesign

struct FormPicking {
    let faces:[FormFace]
    let design:VehicleDesign
    let projection:DeckProjection

    func lookup(_ key:FormKey?) -> FormFace? { key.flatMap {FormGeometry.lookup($0,in:faces)} }

    private func firstSurface(_ pixel:CGPoint) -> (face:FormFace,point:V3)? {
        guard let (origin,direction)=projection.ray(pixel) else {return nil}
        var distance=Float.infinity, nearest:FormFace?
        for f in faces {
            let cap=[2,4].contains(f.key.band)
            var a=f.points[0]
            if cap {
                a=V3(0,a.y,0)
                if case .turret(let i)=f.key.owner {
                    let r=design[mount:i].ring;a.x=Float(r.position);a.z=Float(r.lateral)
                }
            }
            for i in (cap ? 0:1)..<(cap ? f.points.count:f.points.count-1) {
                let u=f.points[i]-a,v=f.points[(i+1)%f.points.count]-a,h=simd_cross(direction,v), det=simd_dot(u,h)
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

    /// Clip the overlay where nearer panels cover the selected plane.
    func masks(for face:FormFace)->[[CGPoint]] {
        let a=face.points[0], b=face.points[1], c=face.points[2]
        var normal=[2,4].contains(face.key.band) ? up:unit(simd_cross(b-a,c-a))
        if simd_dot(projection.eye-a,normal)<0 {normal = -normal}
        var masks=[[CGPoint]]()
        for other in faces {
            if other.key.samePanel(face.key) {continue}
            var clipped=[V3]()
            for i in other.points.indices {
                let p=other.points[i], q=other.points[(i+1)%other.points.count]
                let u=simd_dot(p-a,normal)-0.006, v=simd_dot(q-a,normal)-0.006
                if u>0 {clipped.append(p)}
                if (u>0) != (v>0) {clipped.append(p+(q-p)*(u/(u-v)))}
            }
            if clipped.count>=3 {masks.append(clipped.compactMap {projection.screen($0)})}
        }
        if face.key.owner == .hull && face.key.band==2 {
            for i in 0..<design.mountCount {
                let r=design[mount:i].ring, y=BenchVehicle.deckY(design)
                masks.append((0..<BenchVehicle.segments).compactMap { k in
                    let angle=2*Double.pi*Double(k)/Double(BenchVehicle.segments)
                    return projection.screen(V3(Float(r.position+cos(angle)*r.diameter/2),y,Float(r.lateral+sin(angle)*r.diameter/2)))
                })
            }
        }
        return masks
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

/// A press on a face or edge with a shaping tool. A plain press picks one surface, or keeps the whole selection if the
/// surface is already part of it; Shift or Command adds the surface, or takes it away again. Dragging moves everything
/// selected, with the mirror images, by the same distance.
struct FormDrag {
    let face:FormFace, faces:[FormFace], original:VehicleDesign, start:CGPoint
    let screenAxis:CGVector
    /// A plain click, without dragging, on one surface of several narrows the selection to that surface.
    let narrowOnClick:Bool
    init?(face:FormFace,faces:[FormFace],design:VehicleDesign,start:CGPoint,projection:DeckProjection,narrowOnClick:Bool=false) {
        guard let rule=face.change,let p=projection.screen(face.center),
              let q=projection.screen(face.center+rule.axis*0.10) else {return nil}
        let dx=(q.x-p.x)*10,dy=(q.y-p.y)*10
        // For an end-on axis, vertical dragging still gives a controllable displacement.
        screenAxis=hypot(dx,dy)>=14 ? .init(dx:dx,dy:dy):.init(dx:0,dy:projection.flipped ? -65:65)
        self.face=face;self.faces=faces;original=design;self.start=start;self.narrowOnClick=narrowOnClick
    }
    static func begin(at p:CGPoint,picker:FormPicking,store:WorkshopStore,adding:Bool=false)->Self? {
        guard let face=picker.pick(p,tool:store.formTool) else {
            if !adding {store.formSelection=nil}
            return nil
        }
        let wasSelected=store.formKeys.contains(face.key), several=store.formKeys.count>1
        if adding && wasSelected {store.deselectForm(face.key);return nil}
        store.selectForm(face,adding:adding || wasSelected)
        let faces=store.formKeys.compactMap {picker.lookup($0)}
        return FormDrag(face:face,faces:faces,design:store.design,start:p,projection:picker.projection,narrowOnClick:!adding && wasSelected && several)
    }
    func apply(at p:CGPoint,to store:WorkshopStore) {
        guard store.formSelection != nil, hypot(p.x-start.x,p.y-start.y)>=2 || store.design != original else {return}
        let edit=FormGeometry.edited(original,faces:faces,by:value(at:p,snap:store.snapForm),mirror:store.mirror)
        if edit.design != store.design {store.design=edit.design}
        store.setFormKeys(edit.keys ?? faces.map(\.key))
    }
    /// Ends the press: a click that moved nothing on one of several selected surfaces selects that surface alone.
    func end(on store:WorkshopStore) {
        if narrowOnClick && store.design==original && store.formKeys.contains(face.key) {store.setFormKeys([face.key])}
    }
    func value(at p:CGPoint,snap:Bool)->Double {
        let a=screenAxis
        let distance=Double(((p.x-start.x)*a.dx+(p.y-start.y)*a.dy)/(a.dx*a.dx+a.dy*a.dy))
        return snap ? (distance*20).rounded()/20:distance
    }
}
