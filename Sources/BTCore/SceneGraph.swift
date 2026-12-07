import simd

/// A transform hierarchy of parts. Parents are always added before their children,
/// so a single forward pass resolves every world transform.
public struct SceneGraph {
    public struct Node {
        public var name: String
        public var parent: Int?
        public var local: M4
        public var mesh: MeshID?
        public var materialOrigin: V3
    }
    public private(set) var nodes: [Node] = []
    public private(set) var world: [M4] = []
    public init() {}

    @discardableResult
    public mutating func add(_ name: String, parent: Int? = nil, local: M4 = .identity, mesh: MeshID? = nil, materialOrigin: V3 = .zero) -> Int {
        precondition(parent.map { $0 >= 0 && $0 < nodes.count } ?? true, "Add \(name)'s parent before it.")
        nodes.append(Node(name: name, parent: parent, local: local, mesh: mesh, materialOrigin: materialOrigin))
        world.append(parent.map { world[$0]*local } ?? local)
        return nodes.count-1
    }
    public mutating func setLocal(_ node: Int, _ local: M4) { nodes[node].local = local }

    public mutating func updateWorld() {
        for i in nodes.indices {
            let node = nodes[i]
            world[i] = node.parent.map { world[$0]*node.local } ?? node.local
        }
    }
    public func index(of name: String) -> Int? { nodes.firstIndex { $0.name == name } }

    /// Groups the nodes that carry a mesh into one batch per mesh, in order of first appearance.
    public func drawBatches() -> [DrawBatch] {
        var batches: [DrawBatch] = [], slot: [MeshID: Int] = [:]
        for (i,node) in nodes.enumerated() {
            guard let mesh = node.mesh else { continue }
            let instance = Instance(model: world[i], materialOrigin: node.materialOrigin)
            if let k = slot[mesh] { batches[k].instances.append(instance) }
            else { slot[mesh] = batches.count; batches.append(DrawBatch(mesh: mesh, instances: [instance])) }
        }
        return batches
    }
}
