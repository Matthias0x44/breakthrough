import Foundation
import simd
import BTCore
import BTDesign

/// The engine as the workshop draws it: the design's `EngineLayout`, built from its modular assets in engine space and
/// cached, turned and moved onto its bearers in the hull. Dragging the engine about only re-places the cached mesh.
enum EngineMesh {
    // The engine's palette, shared with the drivetrain's castings.
    static let paint = EnginePaint.paint, ironPaint = EnginePaint.ironPaint, darkPaint = EnginePaint.darkPaint
    static let head = EnginePaint.head, accent = EnginePaint.accent, cream = EnginePaint.cream
    static let steel = EnginePaint.steel, machined = EnginePaint.machined, alloy = EnginePaint.alloy
    static let iron = EnginePaint.iron, rubber = EnginePaint.rubber, copper = EnginePaint.copper, dark = EnginePaint.dark

    static func mesh(_ d: VehicleDesign) -> Mesh { placed(EnginePlacement(d)) }

    /// Engine space to vehicle space is a proper rotation and a shift, so normals turn with the faces and winding holds.
    static func placed(_ place: EnginePlacement) -> Mesh {
        var m = place.layout.mesh
        let o = V3(Float(place.origin.x),Float(place.origin.y),Float(place.origin.z)), dir = Float(place.direction)
        for i in m.vertices.indices {
            let p = m.vertices[i].position, n = m.vertices[i].normal
            m.vertices[i].position = o+V3(-dir*p.y,p.z,-dir*p.x)
            m.vertices[i].normal = V3(-dir*n.y,n.z,-dir*n.x)
        }
        return m
    }
}
