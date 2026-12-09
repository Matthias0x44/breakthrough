import Foundation
import simd
import BTCore
import BTDesign
import BTScene

/// Display geometry for the design sitting on the assembly floor. All positions are in vehicle space.
enum BenchVehicle {
    static let paint=V3(0.30,0.345,0.24), shadow=V3(0.14,0.165,0.13)
    static let floor: Float = 0.065
    static let segments = 48
    static func deckY(_ d: VehicleDesign) -> Float { Float(d.hull.groundClearance+d.hull.height)+floor }

    static func body(_ d: VehicleDesign,cutaway:Bool = false) -> Mesh {
        body(d,scope:cutaway ? .hull:.closed)
    }
    static func body(_ d:VehicleDesign,scope:CutawayScope) -> Mesh {
        let cutaway=scope == .hull
        var m=Mesh()
        let top=deckY(d)
        func sides(_ low: [V3],_ high: [V3],_ c: V3) {
            for i in 0..<4 {let j=(i+1)%4; m.quad(low[i],high[i],high[j],low[j],c,.metal)}
        }
        let rings=FormGeometry.rings(d,.hull)
        let bottom=rings[0], shelf=rings[1], upper=rings[2]
        let waist=shelf.map { V3($0.x,$0.y,Float(d.lowerHullHalfWidth)*($0.z<0 ? -1:1)) }
        var perimeter=upper
        if let grid=d.hull.form?.grid {
            let rows=FormGeometry.expanded(d,.hull,grid)
            perimeter=rows.last!
            let lining=rows.map { ring in
                let height=max(rows[0][0].y+0.045,ring[0].y)
                var surface=ring
                if height>ring[0].y,let hi=rows.firstIndex(where:{$0[0].y>=height}),hi>0 {
                    let low=rows[hi-1],high=rows[hi]
                    let t=(height-low[0].y)/(high[0].y-low[0].y)
                    surface=zip(low,high).map { $0+($1-$0)*t }
                }
                return surface.map { V3($0.x*0.986,height,$0.z*0.98) }
            }
            for i in 0..<rows.count-1 {
                for j in perimeter.indices {
                    let k=(j+1)%perimeter.count
                    m.quad(rows[i][j],rows[i+1][j],rows[i+1][k],rows[i][k],paint,.metal)
                    m.quad(lining[i][k],lining[i+1][k],lining[i+1][j],lining[i][j],shadow,.metal)
                }
            }
            cap(&m,rows[0],origin:.zero,color:shadow,surface:.metal)
            cap(&m,lining[0],origin:.zero,color:shadow,surface:.metal)
            if cutaway {
                for j in perimeter.indices {
                    let k=(j+1)%perimeter.count, lip=lining.last!
                    m.quad(lip[j],perimeter[j],perimeter[k],lip[k],paint,.metal)
                }
            }
        } else {
            sides(bottom,waist,paint); sides(waist,shelf,paint); sides(shelf,upper,paint)
            m.quad(bottom[0],bottom[3],bottom[2],bottom[1],shadow,.metal)

            // Sample the outer wall at the lining's actual elevation. Offsetting a lower
            // corner straight upwards can push the lining through a sloped glacis.
            func lining(_ lower:[V3],_ higher:[V3],at y:Float)->[V3] {
                let t=(y-lower[0].y)/(higher[0].y-lower[0].y)
                return zip(lower,higher).map { a,b in
                    let p=a+(b-a)*t
                    return V3(p.x-copysign(0.035,p.x),y,p.z-copysign(0.028,p.z))
                }
            }
            let low=lining(bottom,waist,at:bottom[0].y+0.045)
            let innerWaist=lining(bottom,waist,at:waist[0].y)
            let innerShelf=lining(shelf,upper,at:shelf[0].y+0.028)
            let step=zip(innerWaist,innerShelf).map { a,b in V3(b.x,b.y,copysign(min(abs(a.z),abs(b.z)),b.z)) }
            let lip=lining(shelf,upper,at:top)
            m.quad(low[0],low[3],low[2],low[1],V3(0.20,0.22,0.18),.metal)
            sides(innerWaist,low,shadow); sides(step,innerWaist,shadow)
            sides(innerShelf,step,shadow); sides(lip,innerShelf,shadow)
            if cutaway { sides(lip,upper,paint) }

        }
        let mounts=(0..<d.mountCount).map {d[mount:$0]}
        // Slice the roof at every polygon vertex. Within a strip, hole boundaries are straight.
        // Joining the remaining spans produces one perforated roof, including off-axis openings.
        if !cutaway {
            let holes = mounts.map { mount -> [(Float,Float)] in
                let r=Float(mount.ring.diameter/2)
                return (0...segments/2).map { i in
                    let a=Float(i)*Float.pi/Float(segments/2)
                    return (Float(mount.ring.position)-r*cos(a),i==0 || i==segments/2 ? 0 : r*sin(a))
                }
            }
            var xs=perimeter.map(\.x)
            for hole in holes {xs.append(contentsOf:hole.map{$0.0})}
            xs=Array(Set(xs)).sorted()
            func span(_ x: Float,_ segment: Int,_ arr: [(Float,Float)]) -> Float {
                let a=arr[segment],b=arr[segment+1]
                return a.1+(b.1-a.1)*((x-a.0)/(b.0-a.0))
            }
            for (a,b) in zip(xs,xs.dropFirst()) where b-a>0.000001 {
                let mid=(a+b)*0.5
                var gaps=[(Float,Float,Float,Float)]()
                for (i,hole) in holes.enumerated() {
                    guard let k=(0..<hole.count-1).first(where:{hole[$0].0<=mid && mid<hole[$0+1].0}) else {continue}
                    let z=Float(mounts[i].ring.lateral),ra=span(a,k,hole),rb=span(b,k,hole)
                    gaps.append((z-ra,z-rb,z+ra,z+rb))
                }
                var crossings=gaps.flatMap { [($0.0,$0.1),($0.2,$0.3)] }
                for j in perimeter.indices {
                    let p=perimeter[j], q=perimeter[(j+1)%perimeter.count]
                    guard min(p.x,q.x)<=mid && mid<max(p.x,q.x) else {continue}
                    let slope=(q.z-p.z)/(q.x-p.x)
                    crossings.append((p.z+(a-p.x)*slope,p.z+(b-p.x)*slope))
                }
                crossings.sort { $0.0+$0.1 < $1.0+$1.1 }
                for k in stride(from:0,to:crossings.count-1,by:2) {
                    let (za,zb)=crossings[k],(endA,endB)=crossings[k+1]
                    let p=V3(a,top,za),q=V3(a,top,endA),r=V3(b,top,endB),s=V3(b,top,zb)
                    m.triangle(p,q,r,paint,.metal); m.triangle(p,r,s,paint,.metal)
                }
            }
        }
        for (index,mount) in mounts.enumerated() {
            let c=V3(Float(mount.ring.position),top,Float(mount.ring.lateral)),r=Float(mount.ring.diameter/2)
            if !cutaway {
                for j in 0..<segments {
                    let a=Float(j)*2 * .pi/Float(segments), b=Float(j+1)*2 * .pi/Float(segments)
                    let u=V3(cos(a),0,sin(a)),v=V3(cos(b),0,sin(b))
                    let innerA=c+r*u+up*0.018,innerB=c+r*v+up*0.018
                    m.quad(innerA,innerB,innerB-up*0.12,innerA-up*0.12,shadow,.bareSteel)
                    m.quad(innerA,innerB,c+(r+0.052)*v+up*0.018,c+(r+0.052)*u+up*0.018,paint,.polishedSteel)
                }
            }
            if !cutaway,let shell=mount.shell {
                let owner=FormOwner.turret(index)
                let rows=shell.form?.grid.map { FormGeometry.expanded(d,owner,$0) } ?? FormGeometry.rings(d,owner)
                for (low,high) in zip(rows,rows.dropFirst()) {
                    for j in low.indices {
                        let k=(j+1)%low.count
                        m.quad(low[j],high[j],high[k],low[k],paint,.castArmor)
                    }
                }
                if scope != .turret(index) {
                    cap(&m,rows.last!,origin:c,color:paint,surface:.castArmor)
                    cap(&m,rows[0],origin:c,color:shadow,surface:.castArmor)
                }
            }
        }
        return m
    }

    private static func cap(_ mesh:inout Mesh,_ ring:[V3],origin:V3,color:V3,surface:Surface) {
        let center=V3(origin.x,ring[0].y,origin.z)
        for j in ring.indices {mesh.triangle(center,ring[(j+1)%ring.count],ring[j],color,surface)}
    }

    static func gear(_ d: VehicleDesign) -> Mesh { WorkshopTracks.mesh(d) }
}
