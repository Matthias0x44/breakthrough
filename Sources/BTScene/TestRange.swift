import BTCore

/// The proving ground and the vehicle on it, with every mesh in one library for the renderer to upload.
public struct TestRange {
    public let library: MeshLibrary
    public let ground: MeshID
    public var vehicle: ReferenceVehicle
    public let lamp: V3 = lampPosition

    public init() {
        var library = MeshLibrary()
        ground = library.add(ProvingGround().mesh)
        vehicle = ReferenceVehicle(library: &library)
        vehicle.apply(VehiclePose())
        self.library = library
    }
    /// Scenery that never moves. The renderer draws its sun shadow once.
    public var staticBatches: [DrawBatch] { [DrawBatch(mesh: ground, instances: [Instance(model: .identity)])] }
}
