import Foundation
import simd

public typealias D3 = SIMD3<Double>
public typealias D2 = SIMD2<Double>

/// Low-poly modelling primitives shared by the engine assets and the drivetrain meshes. A conforming builder works in its own part space
/// and maps each point to vehicle space with `v`, so parts are modelled the way their original Blender assets were.
public protocol MeshKit {
    var mesh: Mesh { get set }
    /// Part space to vehicle space. Must be a proper rotation plus a translation so faces keep their winding.
    func v(_ p: D3) -> V3
}

public extension MeshKit {
    mutating func tri(_ a: D3,_ b: D3,_ c: D3,_ col: V3,_ s: Surface) { mesh.triangle(v(a),v(b),v(c),col,s) }
    mutating func quad(_ a: D3,_ b: D3,_ c: D3,_ d: D3,_ col: V3,_ s: Surface) {
        if simd_distance(a,b) < 1e-9 || simd_distance(c,d) < 1e-9 || simd_distance(b,c) < 1e-9 || simd_distance(d,a) < 1e-9 {
            tri(a,b,c,col,s); tri(a,c,d,col,s); return
        }
        mesh.quad(v(a),v(b),v(c),v(d),col,s)
    }

    static func triangulate(_ pts: [D2]) -> [(Int,Int,Int)] {
        var area = 0.0
        for i in pts.indices { let a = pts[i], b = pts[(i+1)%pts.count]; area += a.x*b.y-b.x*a.y }
        var idx = Array(pts.indices)
        if area < 0 { idx.reverse() }
        func cross(_ a: D2,_ b: D2,_ c: D2) -> Double { (b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x) }
        var out: [(Int,Int,Int)] = []
        while idx.count > 3 {
            var clipped = false
            for n in idx.indices {
                let i0 = idx[(n+idx.count-1)%idx.count], i1 = idx[n], i2 = idx[(n+1)%idx.count]
                let a = pts[i0], b = pts[i1], c = pts[i2]
                guard cross(a,b,c) > 1e-12 else { continue }
                let blocked = idx.contains { j in
                    j != i0 && j != i1 && j != i2 && cross(a,b,pts[j]) >= 0 && cross(b,c,pts[j]) >= 0 && cross(c,a,pts[j]) >= 0
                }
                if blocked { continue }
                out.append((i0,i1,i2)); idx.remove(at:n); clipped = true; break
            }
            if !clipped { break }
        }
        if idx.count == 3 { out.append((idx[0],idx[1],idx[2])) }
        return out
    }

    /// A flat outline swept between two depths. `at` places an outline point at a depth.
    mutating func prism(_ outline: [D2],_ d0: Double,_ d1: Double,_ col: V3,_ s: Surface,at: (D2,Double) -> D3) {
        let n = outline.count
        for i in 0..<n {
            let a = outline[i], b = outline[(i+1)%n]
            quad(at(a,d0),at(b,d0),at(b,d1),at(a,d1),col,s)
        }
        for (i,j,m) in Self.triangulate(outline) {
            tri(at(outline[i],d0),at(outline[j],d0),at(outline[m],d0),col,s)
            tri(at(outline[i],d1),at(outline[m],d1),at(outline[j],d1),col,s)
        }
    }
    /// A prism whose outline is star-shaped round `centre`: the caps are fans from the centre, so long outlines stay cheap.
    /// The outline may run either way round.
    mutating func starPrism(_ outline: [D2],centre: D2,_ d0: Double,_ d1: Double,_ col: V3,_ s: Surface,at: (D2,Double) -> D3) {
        var area = 0.0
        for i in outline.indices { let a = outline[i], b = outline[(i+1)%outline.count]; area += a.x*b.y-b.x*a.y }
        let pts = area < 0 ? Array(outline.reversed()) : outline
        let n = pts.count
        for i in 0..<n {
            let a = pts[i], b = pts[(i+1)%n]
            quad(at(a,d0),at(b,d0),at(b,d1),at(a,d1),col,s)
            tri(at(centre,d0),at(a,d0),at(b,d0),col,s)
            tri(at(centre,d1),at(b,d1),at(a,d1),col,s)
        }
    }
    /// Outline across the engine (x, z), swept along the crank.
    mutating func prismXZ(_ outline: [D2],_ y0: Double,_ y1: Double,_ col: V3,_ s: Surface) {
        prism(outline,y0,y1,col,s) { p,y in D3(p.x,y,p.y) }
    }
    mutating func box(_ lo: D3,_ hi: D3,_ col: V3,_ s: Surface) {
        let a = pointwiseMin(lo,hi), b = pointwiseMax(lo,hi)
        prismXZ([D2(a.x,a.z),D2(b.x,a.z),D2(b.x,b.z),D2(a.x,b.z)],a.y,b.y,col,s)
    }
    mutating func box(centre p: D3,size: D3,_ col: V3,_ s: Surface) { box(p-size/2,p+size/2,col,s) }
    /// A box along arbitrary axes, given its half sizes along each.
    mutating func orientedBox(centre p: D3,axes: (D3,D3,D3),half h: D3,_ col: V3,_ s: Surface) {
        func corner(_ a: Double,_ b: Double,_ c: Double) -> D3 { p+a*h.x*axes.0+b*h.y*axes.1+c*h.z*axes.2 }
        let faces: [[(Double,Double,Double)]] = [
            [(-1,-1,-1),(1,-1,-1),(1,1,-1),(-1,1,-1)],[(-1,-1,1),(-1,1,1),(1,1,1),(1,-1,1)],
            [(-1,-1,-1),(-1,-1,1),(1,-1,1),(1,-1,-1)],[(-1,1,-1),(1,1,-1),(1,1,1),(-1,1,1)],
            [(-1,-1,-1),(-1,1,-1),(-1,1,1),(-1,-1,1)],[(1,-1,-1),(1,-1,1),(1,1,1),(1,1,-1)]]
        for f in faces {
            let q = f.map { corner($0.0,$0.1,$0.2) }
            quad(q[0],q[1],q[2],q[3],col,s)
        }
    }
    static func frame(_ axis: D3) -> (D3,D3) {
        let helper = abs(axis.z) < 0.9 ? D3(0,0,1) : D3(1,0,0)
        let u = simd_normalize(simd_cross(axis,helper))
        return (u,simd_cross(axis,u))
    }
    mutating func cylinder(_ a: D3,_ b: D3,_ r: Double,_ col: V3,_ s: Surface,sides n: Int = 10,end r2: Double? = nil,caps: Bool = true) {
        let (u,w) = Self.frame(simd_normalize(b-a)), rb = r2 ?? r
        for i in 0..<n {
            let t0 = Double(i)/Double(n)*2 * .pi, t1 = Double(i+1)/Double(n)*2 * .pi
            let d0 = cos(t0)*u+sin(t0)*w, d1 = cos(t1)*u+sin(t1)*w
            quad(a+r*d0,a+r*d1,b+rb*d1,b+rb*d0,col,s)
            if caps { tri(a,a+r*d1,a+r*d0,col,s); tri(b,b+rb*d0,b+rb*d1,col,s) }
        }
    }
    /// A turned part: (radius, distance along the axis) pairs swept round the axis.
    mutating func lathe(_ origin: D3,_ axis: D3,_ profile: [D2],_ col: V3,_ s: Surface,sides n: Int = 16) {
        let ax = simd_normalize(axis), (u,w) = Self.frame(ax)
        func point(_ p: D2,_ t: Double) -> D3 { origin+p.y*ax+p.x*(cos(t)*u+sin(t)*w) }
        for (p,q) in zip(profile,profile.dropFirst()) {
            for i in 0..<n {
                let t0 = Double(i)/Double(n)*2 * .pi, t1 = Double(i+1)/Double(n)*2 * .pi
                quad(point(p,t0),point(p,t1),point(q,t1),point(q,t0),col,s)
            }
        }
    }
    static func fillet(_ pts: [D3],_ radius: Double,_ segments: Int = 3) -> [D3] {
        guard pts.count > 2 else { return pts }
        var out = [pts[0]]
        for i in 1..<(pts.count-1) {
            let p = pts[i], a = pts[i-1], c = pts[i+1]
            let da = simd_distance(a,p), dc = simd_distance(c,p), r = min(radius,da/2,dc/2)
            let s0 = p+(a-p)/da*r, s1 = p+(c-p)/dc*r
            for n in 0...segments {
                let t = Double(n)/Double(segments)
                out.append((1-t)*(1-t)*s0+2*(1-t)*t*p+t*t*s1)
            }
        }
        out.append(pts[pts.count-1])
        return out
    }
    /// A tube along a polyline, its rings carried along without twisting.
    mutating func pipe(_ pts: [D3],_ r: Double,_ col: V3,_ s: Surface,sides n: Int = 8,closed: Bool = false,caps: Bool = true) {
        guard pts.count >= 2 else { return }
        let count = pts.count
        func tangent(_ i: Int) -> D3 {
            let prev = closed ? pts[(i+count-1)%count] : pts[max(0,i-1)]
            let next = closed ? pts[(i+1)%count] : pts[min(count-1,i+1)]
            if !closed && i == 0 { return simd_normalize(pts[1]-pts[0]) }
            if !closed && i == count-1 { return simd_normalize(pts[i]-pts[i-1]) }
            return simd_normalize(simd_normalize(pts[i]-prev)+simd_normalize(next-pts[i]))
        }
        var u = Self.frame(tangent(0)).0
        var rings: [[D3]] = []
        for i in 0..<count {
            let t = tangent(i)
            u = simd_normalize(u-simd_dot(u,t)*t)
            let w = simd_cross(t,u)
            rings.append((0..<n).map { m in
                let a = Double(m)/Double(n)*2 * .pi
                return pts[i]+r*(cos(a)*u+sin(a)*w)
            })
        }
        let spans = closed ? count : count-1
        for i in 0..<spans {
            let a = rings[i], b = rings[(i+1)%count]
            for m in 0..<n { quad(a[m],a[(m+1)%n],b[(m+1)%n],b[m],col,s) }
        }
        if caps && !closed {
            for m in 0..<n {
                tri(pts[0],rings[0][(m+1)%n],rings[0][m],col,s)
                tri(pts[count-1],rings[count-1][m],rings[count-1][(m+1)%n],col,s)
            }
        }
    }
    static func convexHull(_ points: [D2]) -> [D2] {
        let p = points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        func cross(_ o: D2,_ a: D2,_ b: D2) -> Double { (a.x-o.x)*(b.y-o.y)-(a.y-o.y)*(b.x-o.x) }
        var lower: [D2] = [], upper: [D2] = []
        for q in p { while lower.count >= 2 && cross(lower[lower.count-2],lower[lower.count-1],q) <= 0 { lower.removeLast() }; lower.append(q) }
        for q in p.reversed() { while upper.count >= 2 && cross(upper[upper.count-2],upper[upper.count-1],q) <= 0 { upper.removeLast() }; upper.append(q) }
        return Array(lower.dropLast()+upper.dropLast())
    }
    static func circle(_ c: D2,_ r: Double,_ n: Int = 20) -> [D2] {
        (0..<n).map { i in let a = Double(i)/Double(n)*2 * .pi; return c+r*D2(sin(a),cos(a)) }
    }
}
