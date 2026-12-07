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
    static func deckY(_ d: VehicleDesign) -> Float { Float(RoofDeck(d.hull).height)+floor }

    static func body(_ d: VehicleDesign,cutaway:Bool = false) -> Mesh {
        var m=Mesh()
        let deck=RoofDeck(d.hull), top=deckY(d)
        let left=Float(deck.rear),right=Float(deck.front),half=Float(deck.halfWidth)
        func sides(_ low: [V3],_ high: [V3],_ c: V3) {
            for i in 0..<4 {let j=(i+1)%4; m.quad(low[i],high[i],high[j],low[j],c,.metal)}
        }
        let rings=FormGeometry.rings(d,.hull)
        let bottom=rings[0], shelf=rings[1], upper=rings[2]
        let waist=shelf.map { V3($0.x,$0.y,Float(d.lowerHullHalfWidth)*($0.z<0 ? -1:1)) }
        sides(bottom,waist,shadow); sides(waist,shelf,paint); sides(shelf,upper,paint)
        m.quad(bottom[0],bottom[3],bottom[2],bottom[1],shadow,.metal)

        func inset(_ ring:[V3],dy:Float)->[V3] {
            ring.map {V3($0.x-($0.x<0 ? -0.028:0.028),$0.y+dy,$0.z-($0.z<0 ? -0.024:0.024))}
        }
        let low=inset(bottom,dy:0.045), innerWaist=inset(waist,dy:0.025)
        let innerShelf=inset(shelf,dy:0.025), lip=inset(upper,dy:0)
        m.quad(low[0],low[3],low[2],low[1],V3(0.20,0.22,0.18),.metal)
        sides(innerWaist,low,shadow); sides(innerShelf,innerWaist,shadow); sides(lip,innerShelf,shadow)
        if cutaway { sides(lip,upper,paint) }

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
            var xs=[left,right]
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
                gaps.sort { $0.0+$0.1 < $1.0+$1.1 }
                var za = -half, zb = -half
                func panel(_ endA: Float,_ endB: Float) {
                    let p=V3(a,top,za),q=V3(a,top,endA),r=V3(b,top,endB),s=V3(b,top,zb)
                    m.triangle(p,q,r,paint,.metal); m.triangle(p,r,s,paint,.metal)
                }
                for g in gaps {panel(g.0,g.1); za=g.2;zb=g.3}
                panel(half,half)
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
            if mount.shell != nil {m.loft(FormGeometry.rings(d,.turret(index)),paint,.castArmor)}
        }
        return m
    }

    static func gear(_ d: VehicleDesign) -> Mesh { WorkshopTracks.mesh(d) }
}
