import simd
import Foundation

/// One flat-shaded vertex. The layout matches `Vertex` in Common.metal (64-byte stride).
public struct Vertex {
    public var position: V3
    public var normal: V3
    /// Linear pigment in rgb, `Surface` raw value in w.
    public var pigment: V4
    /// Distance in metres from this point to each perimeter edge of its face, for edge wear.
    public var edgeDistance: V4
    public init(position: V3, normal: V3, pigment: V4, edgeDistance: V4) {
        self.position = position; self.normal = normal; self.pigment = pigment; self.edgeDistance = edgeDistance
    }
}

/// Material families. Raw values are read by the shaders, so append new cases only.
public enum Surface: Int { case metal, ground, wood, concrete, enamel, lamp, rubber, foliage, rangeSign, turretPlate, castArmor, bareSteel, polishedSteel, trackSteel, canvas, glass, grass,
    // Workshop: floor slab, floor marking paint, hazard stripes, corrugated cladding, daylight openings, painted steelwork.
    slab, floorPaint, hazard, cladding, daylight, paintedSteel, blackenedSteel, shoeSteel
    public var hasEdgeWear: Bool {
        switch self {
        case .metal, .castArmor, .concrete, .rangeSign, .turretPlate, .paintedSteel: return true
        default: return false
        }
    }
}

public struct Mesh {
    public var vertices: [Vertex] = []
    public init() {}
    public var triangleCount: Int { vertices.count/3 }
    /// Moves every vertex by `offset`, typically to put a part's pivot at its local origin.
    public func translated(by offset: V3) -> Mesh {
        var moved = self
        for i in moved.vertices.indices { moved.vertices[i].position += offset }
        return moved
    }
    public mutating func triangle(_ a: V3,_ b: V3,_ c: V3,_ color: V3,_ m: Surface, _ ea: V4 = V4(repeating:32), _ eb: V4 = V4(repeating:32), _ ec: V4 = V4(repeating:32)) {
        let cross = simd_cross(b-a,c-a)
        guard simd_length_squared(cross)>1e-12 else { return }
        let n = unit(cross), p = V4(color,Float(m.rawValue))
        vertices.append(Vertex(position:a,normal:n,pigment:p,edgeDistance:ea))
        vertices.append(Vertex(position:b,normal:n,pigment:p,edgeDistance:eb))
        vertices.append(Vertex(position:c,normal:n,pigment:p,edgeDistance:ec))
    }
    public mutating func quad(_ a: V3,_ b: V3,_ c: V3,_ d: V3,_ color: V3,_ m: Surface, rimsOnly: Bool = false) {
        guard m.hasEdgeWear else { triangle(a,b,c,color,m); triangle(a,c,d,color,m); return }
        // Distance to the actual perimeter in metres, interpolated across both triangles.
        // The diagonal used to triangulate the face never becomes a chipped edge.
        let ab = unit(b-a), bc = unit(c-b), cd = unit(d-c), da = unit(a-d)
        func distances(_ p: V3) -> V4 {
            V4(simd_length(simd_cross(p-a,ab)), rimsOnly ? 32 : simd_length(simd_cross(p-b,bc)),
               simd_length(simd_cross(p-c,cd)), rimsOnly ? 32 : simd_length(simd_cross(p-d,da)))
        }
        let A=distances(a), B=distances(b), C=distances(c), D=distances(d)
        triangle(a,b,c,color,m,A,B,C); triangle(a,c,d,color,m,A,C,D)
    }
    // Perimeters are clockwise viewed from above. Each ring can have a different footprint.
    public mutating func loft(_ rings: [[V3]],_ color: V3,_ m: Surface = .metal) {
        let n = rings[0].count
        for (lower,upper) in zip(rings,rings.dropFirst()) {
            for i in 0..<n { let j = (i+1)%n; quad(lower[i],upper[i],upper[j],lower[j],color,m) }
        }
        for i in 1..<(n-1) {
            let top = rings.last!, base = rings[0]
            triangle(top[0],top[i+1],top[i],color,m)
            triangle(base[0],base[i],base[i+1],color,m)
        }
    }
    public mutating func box(_ c: V3,_ size: V3,_ color: V3,_ m: Surface = .metal, angle: Float = 0) {
        let h = size*0.5
        func ring(_ y: Float) -> [V3] {
            [V3(-h.x,y,-h.z),V3(h.x,y,-h.z),V3(h.x,y,h.z),V3(-h.x,y,h.z)].map {
                c + V3($0.x*cos(angle)-$0.y*sin(angle),$0.x*sin(angle)+$0.y*cos(angle),$0.z)
            }
        }
        loft([ring(-h.y),ring(h.y)],color,m)
    }
    public mutating func tube(_ a: V3,_ b: V3,_ r: Float,_ s: Float,_ color: V3,_ m: Surface = .metal,_ sides: Int = 8) {
        let axis = unit(b-a), u = unit(simd_cross(abs(axis.y)>0.9 ? V3(1,0,0) : up,axis)), v = simd_cross(axis,u)
        for i in 0..<sides {
            let t = Float(i)*2 * .pi/Float(sides), t2 = Float(i+1)*2 * .pi/Float(sides)
            let d = cos(t)*u+sin(t)*v, e = cos(t2)*u+sin(t2)*v
            quad(a+r*d,a+r*e,b+s*e,b+s*d,color,m,rimsOnly:true)
            triangle(a,a+r*e,a+r*d,color,m); triangle(b,b+s*d,b+s*e,color,m)
        }
    }
    public mutating func line(_ a: V3,_ b: V3,_ r: Float,_ col: V3,_ m: Surface = .metal) { tube(a,b,r,r,col,m,5) }
}
