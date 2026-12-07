import simd

public extension M4 {
    static let identity = matrix_identity_float4x4

    static func translation(_ t: V3) -> M4 {
        var m = matrix_identity_float4x4
        m.columns.3 = V4(t,1)
        return m
    }
    /// Right-handed rotation of `angle` radians about `axis`.
    static func rotation(_ angle: Float, axis: V3) -> M4 { M4(simd_quatf(angle: angle, axis: unit(axis))) }

    /// Where this transform places the local origin.
    var origin: V3 { V3(columns.3.x, columns.3.y, columns.3.z) }
    func transformPoint(_ p: V3) -> V3 { let r = self*V4(p,1); return V3(r.x,r.y,r.z) }
}
