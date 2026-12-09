import simd
import Foundation
import BTCore
import BTDesign

/// One local assembly faces forward, with the outer wheel face at positive z.
private struct TrackBuilder {
    let d: VehicleDesign
    let fit: TrackLayout
    var mesh = Mesh()
    let pressed = V3(0.285,0.302,0.322), casting = V3(0.21,0.222,0.236)
    let steel = V3(0.23,0.239,0.25), worn = V3(0.44,0.45,0.46), rubber = V3(0.155,0.155,0.14)
    let tubRings:[[V3]]
    let shoePlanes: [SIMD3<Float>]
    init(_ design: VehicleDesign) {
        d=design
        if let grid=design.hull.form?.grid {
            tubRings=Array(FormGeometry.expanded(design,.hull,grid).prefix(grid.rows.filter{$0<=1}.count))
        } else {tubRings=[]}
        let layout=TrackLayout(design)
        fit=layout
        shoePlanes=(0..<layout.links).map { i in
            let a=layout.path.point(at:Float(i)*layout.pitch)
            let b=layout.path.point(at:Float(i+1)*layout.pitch)
            let t=simd_normalize(b-a), n=SIMD2(t.y,-t.x)
            return SIMD3(n.x,n.y,simd_dot(a,n)-layout.innerDepth)
        }
    }
    func point(_ c: SIMD2<Float>,_ z: Float) -> V3 { V3(c.x,c.y,z) }

    /// A hollow circular band. Its four surfaces also serve as the webs of the tooth crowns.
    mutating func band(_ c: SIMD2<Float>,inner: Float,profile: [(angle:Float,r:Float)],
                       z: ClosedRange<Float>,color: V3,material: Surface, polishedAbove: Float? = nil) {
        func at(_ a: Float,_ r: Float,_ h: Float) -> V3 { V3(c.x+cos(a)*r,c.y+sin(a)*r,h) }
        for i in profile.indices {
            let a=profile[i], b=profile[(i+1)%profile.count]
            let lo=z.lowerBound, hi=z.upperBound
            let ai=at(a.angle,inner,lo), bi=at(b.angle,inner,lo)
            let ao=at(a.angle,a.r,lo), bo=at(b.angle,b.r,lo)
            let shift=V3(0,0,hi-lo)
            mesh.quad(ai,bi,bo,ao,color,material)
            mesh.quad(ai+shift,ao+shift,bo+shift,bi+shift,color,material)
            if let limit=polishedAbove, max(a.r,b.r)>limit {
                mesh.quad(ao,bo,bo+shift,ao+shift,worn,.polishedSteel)
            } else {
                mesh.quad(ao,bo,bo+shift,ao+shift,color,material)
            }
            mesh.quad(bi,ai,ai+shift,bi+shift,color,material)
        }
    }
    func circle(_ r: Float,_ sides: Int) -> [(Float,Float)] {
        (0..<sides).map { (2 * .pi*Float($0)/Float(sides),r) }
    }
    mutating func drum(_ c: SIMD2<Float>,_ a: Float,_ b: Float,_ r: Float,_ s: Float,_ color: V3,_ surface: Surface,_ n: Int=16) {
        mesh.tube(point(c,a),point(c,b),r,s,color,surface,n)
    }
    mutating func hub(_ c: SIMD2<Float>,_ outer: Float,_ radius: Float,_ bolts: Int) {
        let lip=min(radius*0.12,fit.width*0.045)
        drum(c,outer,outer+lip,radius,radius*0.85,casting,.blackenedSteel,12)
        for j in 0..<bolts {
            let a=2 * Float.pi*Float(j)/Float(bolts)
            let stud=c+SIMD2(cos(a),sin(a))*radius*0.65
            drum(stud,outer+lip,outer+lip*1.42,radius*0.095,radius*0.09,worn,.bareSteel,6)
        }
    }

    mutating func wheelPair(_ c: SIMD2<Float>,_ radius: Float,_ lane: ClosedRange<Float>,bolts:Int) {
        let lo=lane.lowerBound*fit.width, hi=lane.upperBound*fit.width
        // Only the small axle crosses the open guide channel between the tyres.
        drum(c,-lo,lo,radius*0.23,radius*0.23,steel,.bareSteel,12)
        // A flat shoe cuts inside the mathematical belt arc. Form the small tyre
        // contact patch against the actual shoe planes, including the two ground-run transitions.
        let tyre=circle(radius,20).map { angle, radius -> (Float,Float) in
            let ray=SIMD2(cos(angle),sin(angle))
            var edge=radius
            for plane in shoePlanes {
                let n=SIMD2(plane.x,plane.y), alignment=simd_dot(n,ray)
                if alignment>0.001 {edge=min(edge,(plane.z-simd_dot(n,c))/alignment)}
            }
            return (angle,edge)
        }
        for side: Float in [-1,1] {
            let back=lo*side, face=hi*side, t=face-back
            let thickness=min(back,face)...max(back,face)
            band(c,inner:radius*0.81,profile:tyre,z:thickness,color:rubber,material:.rubber)
            // Dished pressed centre, raised lip and a bolted bearing cap.
            drum(c,back,back+t*0.73,radius*0.812,radius*0.812,pressed,.blackenedSteel,20)
            drum(c,back+t*0.73,face,radius*0.71,radius*0.35,pressed,.blackenedSteel,20)
            let a=back+t*0.735, b=face
            band(c,inner:radius*0.746,profile:circle(radius*0.811,20),z:min(a,b)...max(a,b),color:pressed,material:.blackenedSteel)
        }
        hub(c,hi,radius*0.32,bolts)
    }

    mutating func sprocket(_ c: SIMD2<Float>) {
        let r=fit.pitchRadius, w=fit.width
        let step=2 * Float.pi/Float(fit.teeth)
        let root=r-min(fit.pitch*0.21,r*0.17), tip=r+fit.outerDepth*0.56
        var profile=[(Float,Float)]()
        // Pin zero sits in a valley at twelve o'clock. The crest falls midway between pins.
        for j in 0..<fit.teeth {
            let valley=Float.pi/2+Float(j)*step
            for (fraction,radius): (Float,Float) in [(0,root),(0.24,root),(0.40,tip),(0.60,tip),(0.76,root)] {
                profile.append((valley+fraction*step,radius))
            }
        }
        drum(c,-w*0.41,w*0.41,r*0.37,r*0.37,casting,.blackenedSteel)
        for side: Float in [-1,1] {
            let z=side*w*0.395, half=w*0.026
            band(c,inner:r*0.68,profile:profile,z:z-half...z+half,color:steel,material:.shoeSteel,polishedAbove:root+0.001)
            for j in 0..<7 {
                let a=2 * Float.pi*Float(j)/7
                let v=SIMD2<Float>(cos(a),sin(a))
                let mid=c+v*r*0.505
                mesh.box(point(mid,z),V3(r*0.39,r*0.17,half*1.8),pressed,.blackenedSteel,angle:a)
            }
        }
        hub(c,w*0.41,r*0.34,8)
    }

    /// A boss beds into the sloping hull side. A separate arm and spindle carry the wheel.
    mutating func support(_ c: SIMD2<Float>,_ pivot: SIMD2<Float>,_ r:Float,_ spindleEnd:Float, torsion:Bool=false) {
        let hull=d.hull, base=Float(hull.groundClearance), rise=Float(hull.height*d.shoulderFraction)
        let y=min(base+rise*0.83,max(base+rise*0.09,pivot.y))
        let fraction=(y-base)/rise, profile=hull.form ?? BodyForm()
        let fore=Float(hull.length)*min(0.39,Float(profile.foot.front)*0.42*(1-fraction)+Float(profile.belt.front)*0.5*fraction-0.035)
        let aft=Float(hull.length)*min(0.39,Float(profile.foot.rear)*0.44*(1-fraction)+Float(profile.belt.rear)*0.5*fraction-0.035)
        let x=min(fore,max(-aft,pivot.x))
        var half=Float(d.tubFloorWidth)*(1-fraction)+Float(d.lowerHullHalfWidth)*fraction
        if !tubRings.isEmpty {
            let height=y+BenchVehicle.floor
            let hi=tubRings.dropFirst().firstIndex(where:{$0[0].y>=height}) ?? tubRings.count-1
            let lo=tubRings[hi-1],upper=tubRings[hi]
            let t=max(0,min(1,(height-lo[0].y)/(upper[0].y-lo[0].y)))
            let ring=zip(lo,upper).map { $0+($1-$0)*t }
            let station=d.runningGear.sprocket == .front ? x:-x
            for j in ring.indices {
                let a=ring[j],b=ring[(j+1)%ring.count]
                if a.z>=0 && b.z>=0 && min(a.x,b.x)<=station && max(a.x,b.x)>=station && abs(b.x-a.x)>0.00001 {
                    half=a.z+(b.z-a.z)*(station-a.x)/(b.x-a.x);break
                }
            }
        }
        let wall=half-fit.offset
        let bearing=SIMD2(x,y)
        let armZ = -fit.width*0.405
        let neck=min(r*0.15,fit.width*0.075)
        drum(bearing,wall-neck*0.45,armZ-neck*0.55,r*0.32,r*0.265,casting,.blackenedSteel,10)
        if torsion {
            // Each half-bar runs inboard to a keyed socket on the belly. Leave the
            // centre seam clear so the opposite assembly has its own anchor.
            let socketZ = -fit.offset + min(0.085,Float(d.lowerHullHalfWidth)*0.16)
            let barRadius = min(r*0.095,(y-base)*0.37)
            drum(bearing,socketZ,wall,barRadius,barRadius,steel,.bareSteel,8)
            mesh.box(V3(x,(base+y+barRadius)/2,socketZ),
                     V3(barRadius*3.9,y+barRadius-base,barRadius*3),casting,.blackenedSteel)
        }
        mesh.tube(point(bearing,armZ),point(c,armZ),r*0.21,r*0.16,pressed,.blackenedSteel,8)
        drum(bearing,armZ-neck,armZ+neck,r*0.245,r*0.23,pressed,.blackenedSteel,12)
        drum(c,armZ-neck,spindleEnd,r*0.195,r*0.17,steel,.bareSteel,12)
    }

    mutating func wheels() {
        let r=fit.roadRadius, spacing=fit.run/Float(fit.wheelCount-1)
        let interleaved=d.runningGear.suspension.allowsOverlap
        for i in 0..<fit.wheelCount {
            let c=SIMD2(-fit.run/2+Float(i)*spacing,fit.roadY)
            let lane:ClosedRange<Float> = interleaved ? (i.isMultiple(of:2) ? 0.085...0.17:0.235...0.325):0.09...0.31
            let lift=min(r*0.80,Float(d.runningGear.suspensionTravel))
            support(c,c+SIMD2(-min(spacing*0.39,r*0.85),lift),r,-lane.upperBound*fit.width,
                    torsion:d.runningGear.suspension == .torsionBar || interleaved)
            wheelPair(c,r,lane,bolts:6)
        }
        let drive=SIMD2(fit.driveX,fit.endY), idler=SIMD2(-fit.idlerX,fit.endY)
        support(drive,drive+SIMD2(-fit.pitchRadius*0.56,fit.pitchRadius*0.34),fit.pitchRadius,-fit.width*0.37)
        // Final-drive bell nests behind the inner spider and stops below the tooth roots.
        drum(drive,-fit.width*0.446,-fit.width*0.405,fit.pitchRadius*0.55,fit.pitchRadius*0.43,pressed,.blackenedSteel)
        sprocket(drive)
        let idlerR=fit.pitchRadius*cos(.pi/Float(fit.teeth))-fit.innerDepth-0.002
        support(idler,idler+SIMD2(idlerR*0.92,idlerR*0.23),idlerR,-fit.width*0.30)
        wheelPair(idler,idlerR,0.10...0.31,bolts:6)
        for j in 0..<fit.rollerCount {
            let x = -fit.run/2+fit.run*Float(j+1)/Float(fit.rollerCount+1)
            let c=SIMD2(x,fit.top-fit.innerDepth-fit.rollerRadius)
            support(c,c+SIMD2(0,-fit.rollerRadius*0.7),fit.rollerRadius,-fit.width*0.27)
            wheelPair(c,fit.rollerRadius,0.1...0.28,bolts:3)
        }
    }

    mutating func shoes() {
        let w=fit.width, inner=fit.innerDepth, outer=fit.outerDepth
        for i in 0..<fit.links {
            let a=fit.path.point(at:Float(i)*fit.pitch), b=fit.path.point(at:Float(i+1)*fit.pitch)
            let mid=(a+b)/2, tangent=simd_normalize(b-a), normal=SIMD2(tangent.y,-tangent.x)
            let length=simd_distance(a,b)
            // Shape coordinates are fractions of the shoe chord and width; h is radially outwards.
            func pos(_ x:Float,_ h:Float,_ z:Float) -> V3 {
                let p=mid+tangent*(length*x)+normal*h
                return V3(p.x,p.y,w*z)
            }
            func block(_ outline:[SIMD2<Float>],from:Float,to:Float,scale:SIMD2<Float> = .one,_ color:V3,_ material:Surface) {
                let centroid=outline.reduce(.zero,+)/Float(outline.count)
                let bottom=outline.map{pos($0.x,from,$0.y)}
                let top=outline.map{ p -> V3 in
                    let q=centroid+(p-centroid)*scale
                    return pos(q.x,to,q.y)
                }
                for k in outline.indices {
                    let j=(k+1)%outline.count
                    mesh.quad(bottom[k],bottom[j],top[j],top[k],color,material)
                }
                for k in 1..<(outline.count-1) {
                    mesh.triangle(top[0],top[k],top[k+1],color,material)
                    mesh.triangle(bottom[0],bottom[k+1],bottom[k],color,material)
                }
            }
            func rect(_ x:Float,_ z:Float,_ hx:Float,_ hz:Float)->[SIMD2<Float>] {
                [SIMD2(x-hx,z-hz),SIMD2(x+hx,z-hz),SIMD2(x+hx,z+hz),SIMD2(x-hx,z+hz)]
            }
            // A cast shoe, with an exposed shoulder on either side of the rubber pad.
            block(rect(0,0,0.414,0.335),from:-inner,to:outer*0.30,steel,.shoeSteel)
            for side:Float in [-1,1] {
                let shape:[SIMD2<Float>]=[SIMD2(-0.38,0.012),SIMD2(0.02,0.012),SIMD2(0.38,0.317),SIMD2(-0.09,0.317)]
                var chevron=shape.map{SIMD2($0.x,$0.y*side)}
                if side<0 {chevron.reverse()}
                block(chevron,from:outer*0.30,to:outer,scale:SIMD2(0.96,0.98),rubber,.rubber)
                // Two pin bosses and a narrow bridge make the end connector. Its open
                // interval between joints gives each crown tooth a clear path.
                block(rect(-0.5,side*0.416,0.151,0.084),from:-inner*0.76,to:outer*0.56,
                      scale:SIMD2(0.86,0.92),steel,.shoeSteel)
                for x:Float in [-0.56,-0.44] {
                    let z0=side*0.332,z1=side*0.507
                    mesh.tube(pos(x,0,z0),pos(x,0,z1),length*0.08,length*0.076,worn,.bareSteel,8)
                }
                // Knuckles continue the cast shoe to its pins on the inner face.
                block(rect(-0.451,side*0.26,0.086,0.066),from:-inner*0.86,to:outer*0.27,steel,.shoeSteel)
                block(rect(0.444,side*0.15,0.084,0.044),from:-inner*0.86,to:outer*0.27,steel,.shoeSteel)
            }
            // Pin shafts connect both end connectors, just inside the pad edges.
            for x:Float in [-0.56,-0.44] {
                mesh.tube(pos(x,0,-0.335),pos(x,0,0.335),length*0.063,length*0.063,steel,.bareSteel,8)
            }
            let horn=min(fit.roadRadius*0.37,w*0.19,length*0.63,fit.rollerCount>0 ? fit.rollerRadius*0.57:1)
            block(rect(0,0,0.22,0.047),from:-inner-horn,to:-inner,scale:SIMD2(2.0,1.24),casting,.shoeSteel)
        }
    }
}

enum WorkshopTracks {
    static let ground: Float = 0.051
    static func mesh(_ design:VehicleDesign) -> Mesh {
        var builder=TrackBuilder(design)
        builder.wheels(); builder.shoes()
        let source=builder.mesh.vertices, mirrorX:Float=design.runningGear.sprocket == .front ? 1 : -1
        var result=Mesh()
        result.vertices.reserveCapacity(source.count*2)
        for side:Float in [-1,1] {
            let scale=V3(mirrorX,1,side), shift=V3(0,ground,side*builder.fit.offset)
            let reverse=side*mirrorX<0
            for i in stride(from:0,to:source.count,by:3) {
                for j in 0..<3 {
                    var v=source[i+(reverse ? 2-j:j)]
                    v.position=v.position*scale+shift; v.normal *= scale
                    result.vertices.append(v)
                }
            }
        }
        return result
    }
}
