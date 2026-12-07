/// Index of a mesh in a `MeshLibrary`, and of its GPU copy in the renderer.
public typealias MeshID = Int

/// One placed copy of a mesh. The layout matches `Instance` in Common.metal (80-byte stride).
public struct Instance {
    public var model: M4
    /// Where the part's local origin sits in its owner's rest pose. The shader evaluates wear, grime and markings
    /// at local position + this offset, so surface detail stays fixed to the part while it moves.
    public var materialOrigin: V4
    public init(model: M4, materialOrigin: V3 = .zero) {
        self.model = model; self.materialOrigin = V4(materialOrigin,0)
    }
}

/// Every instance of one mesh for one frame, drawn with a single instanced call.
public struct DrawBatch {
    public var mesh: MeshID
    public var instances: [Instance]
    public init(mesh: MeshID, instances: [Instance]) { self.mesh = mesh; self.instances = instances }
}

/// Meshes in the order the renderer uploads them.
public struct MeshLibrary {
    public private(set) var meshes: [Mesh] = []
    public init() {}
    public mutating func add(_ mesh: Mesh) -> MeshID { meshes.append(mesh); return meshes.count-1 }
    public subscript(id: MeshID) -> Mesh { meshes[id] }
}
