import simd
import Foundation

public typealias V3 = SIMD3<Float>
public typealias V4 = SIMD4<Float>
public typealias M4 = simd_float4x4

public let up = V3(0,1,0)
@inlinable public func unit(_ v: V3) -> V3 { simd_normalize(v) }
@inlinable public func mix(_ a: V3, _ b: V3, _ t: Float) -> V3 { a + (b-a)*t }

/// View matrix looking from `eye` towards `target`, with +Y up.
public func lookAt(_ eye: V3,_ target: V3) -> M4 {
    let z = unit(eye-target), x = unit(simd_cross(up,z)), y = simd_cross(z,x)
    return M4(rows: [V4(x,-simd_dot(x,eye)),V4(y,-simd_dot(y,eye)),V4(z,-simd_dot(z,eye)),V4(0,0,0,1)])
}
/// Right-handed perspective projection with a 0…1 depth range.
public func perspective(_ fov: Float,_ aspect: Float) -> M4 {
    let s = 1/tan(fov/2), n: Float = 0.15, f: Float = 520
    return M4(rows:[V4(s/aspect,0,0,0),V4(0,s,0,0),V4(0,0,f/(n-f),n*f/(n-f)),V4(0,0,-1,0)])
}

public struct RandomSeries {
    public var seed: UInt64
    public init(seed: UInt64 = 0x1937853) { self.seed = seed }
    public mutating func next() -> Float {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Float(seed >> 40)/16777216
    }
    public mutating func range(_ a: Float,_ b: Float) -> Float { a+(b-a)*next() }
}

public enum RangeError: LocalizedError {
    case message(String)
    public var errorDescription: String? { if case let .message(s) = self { return s }; return nil }
}
