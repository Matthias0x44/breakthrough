import simd
import Foundation

/// The centre line of a track belt: straight runs tangent to each wheel, joined by arcs round them.
/// Coordinates are (x forward, y up) in the plane of one track.
public struct TrackPath {
    public struct Wheel {
        public var center: SIMD2<Float>
        public var radius: Float
        public init(center: SIMD2<Float>, radius: Float) { self.center = center; self.radius = radius }
    }
    private enum Piece {
        case straight(SIMD2<Float>,SIMD2<Float>)
        case arc(center: SIMD2<Float>, radius: Float, start: Float, sweep: Float)
    }
    private struct Segment { let piece: Piece; let start: Float; let length: Float }
    private let segments: [Segment]
    public let length: Float

    /// Wraps the belt round the outside of `wheels`, listed anticlockwise as seen from +z (the vehicle's right).
    /// Arc length 0 is where the belt leaves the first wheel.
    public init(wrapping wheels: [Wheel]) {
        precondition(wheels.count>=2, "A track needs at least two wheels to wrap.")
        let n = wheels.count
        // Unit normal from each wheel's centre to where the belt leaves it for the next wheel.
        let departures: [SIMD2<Float>] = (0..<n).map { i in
            let a = wheels[i], b = wheels[(i+1)%n]
            let d = b.center-a.center, dir = simd_normalize(d)
            let right = SIMD2<Float>(dir.y,-dir.x), s = (a.radius-b.radius)/simd_length(d)
            return right*sqrt(max(0,1-s*s))+dir*s
        }
        var segments: [Segment] = [], total: Float = 0
        for i in 0..<n {
            let a = wheels[i], b = wheels[(i+1)%n], normal = departures[i]
            let from = a.center+a.radius*normal, to = b.center+b.radius*normal
            segments.append(Segment(piece:.straight(from,to),start:total,length:simd_distance(from,to)))
            total += simd_distance(from,to)
            let leave = departures[(i+1)%n]
            let start = atan2(normal.y,normal.x)
            var sweep = atan2(leave.y,leave.x)-start
            while sweep<0 { sweep += 2 * .pi }
            while sweep>=2 * .pi { sweep -= 2 * .pi }
            segments.append(Segment(piece:.arc(center:b.center,radius:b.radius,start:start,sweep:sweep),start:total,length:b.radius*sweep))
            total += b.radius*sweep
        }
        self.segments = segments
        length = total
    }

    /// Point at `distance` along the belt, wrapping in both directions.
    public func point(at distance: Float) -> SIMD2<Float> {
        var s = distance.truncatingRemainder(dividingBy:length)
        if s<0 { s += length }
        let segment = segments.first { s < $0.start+$0.length } ?? segments[segments.count-1]
        let t = segment.length>0 ? min(1,(s-segment.start)/segment.length) : 0
        switch segment.piece {
        case let .straight(a,b): return a+(b-a)*t
        case let .arc(center,radius,start,sweep):
            let angle = start+sweep*t
            return center+radius*SIMD2<Float>(cos(angle),sin(angle))
        }
    }
}
