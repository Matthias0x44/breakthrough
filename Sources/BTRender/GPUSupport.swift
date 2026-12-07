import Metal
import BTCore

/// Allocates a private GPU texture to render into.
public func makeRenderTarget(_ device: MTLDevice,_ format: MTLPixelFormat,_ width: Int,_ height: Int,_ usage: MTLTextureUsage) throws -> MTLTexture {
    let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:format,width:width,height:height,mipmapped:false)
    td.storageMode = .private; td.usage = usage
    guard let t = device.makeTexture(descriptor:td) else { throw RangeError.message("Unable to allocate a \(width) × \(height) render target.") }
    return t
}

public struct RenderStats {
    public var drawCalls = 0, instances = 0, triangles = 0
    public init() {}
    static func += (a: inout RenderStats, b: RenderStats) {
        a.drawCalls += b.drawCalls; a.instances += b.instances; a.triangles += b.triangles
    }
}

/// Compiles Common.metal followed by `name`.metal, both shipped as source in the app bundle, into one library.
func shaderLibrary(_ device: MTLDevice,_ name: String) throws -> MTLLibrary {
    var source = ""
    for file in ["Common",name] {
        guard let url = Bundle.main.url(forResource:file,withExtension:"metal") else { throw RangeError.message("\(file).metal is missing from the app bundle.") }
        source += try String(contentsOf:url)+"\n"
    }
    return try device.makeLibrary(source:source,options:nil)
}

enum Blend { case opaque, alpha, additive }

func makePipeline(_ device: MTLDevice,_ library: MTLLibrary,vertex: String,fragment: String?,color: MTLPixelFormat,depth: Bool,blend: Blend = .opaque) throws -> MTLRenderPipelineState {
    let d = MTLRenderPipelineDescriptor(); d.label = fragment ?? vertex
    guard let v = library.makeFunction(name:vertex) else { throw RangeError.message("Shader function \(vertex) is missing.") }
    d.vertexFunction = v
    if let fragment {
        guard let f = library.makeFunction(name:fragment) else { throw RangeError.message("Shader function \(fragment) is missing.") }
        d.fragmentFunction = f; d.colorAttachments[0].pixelFormat = color
    }
    if depth { d.depthAttachmentPixelFormat = .depth32Float }
    if blend != .opaque, let a = d.colorAttachments[0] {
        a.isBlendingEnabled = true
        a.sourceRGBBlendFactor = blend == .alpha ? .sourceAlpha : .one
        a.destinationRGBBlendFactor = blend == .alpha ? .oneMinusSourceAlpha : .one
        a.sourceAlphaBlendFactor = .one; a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
    }
    return try device.makeRenderPipelineState(descriptor:d)
}

func makeDepthState(_ device: MTLDevice,write: Bool) throws -> MTLDepthStencilState {
    let d = MTLDepthStencilDescriptor(); d.depthCompareFunction = .lessEqual; d.isDepthWriteEnabled = write
    guard let s = device.makeDepthStencilState(descriptor:d) else { throw RangeError.message("Unable to make depth state.") }
    return s
}

/// One instanced draw: a mesh and a run of instances in an instance buffer.
struct InstancedDraw { let mesh: MeshID; let offset: Int; let count: Int }

/// Packs draw batches into an instance buffer, each run aligned for `setVertexBuffer(offset:)`.
enum InstanceLayout {
    static let alignment = 256
    static func pack(_ batches: [DrawBatch]) -> (bytes: Int, draws: [InstancedDraw]) {
        var offset = 0, draws: [InstancedDraw] = []
        for b in batches where !b.instances.isEmpty {
            draws.append(InstancedDraw(mesh:b.mesh,offset:offset,count:b.instances.count))
            let bytes = b.instances.count*MemoryLayout<Instance>.stride
            offset += (bytes+alignment-1)/alignment*alignment
        }
        return (offset,draws)
    }
    static func write(_ batches: [DrawBatch],_ draws: [InstancedDraw],into buffer: MTLBuffer) {
        var k = 0
        for b in batches where !b.instances.isEmpty {
            let destination = buffer.contents().advanced(by:draws[k].offset)
            b.instances.withUnsafeBytes { destination.copyMemory(from:$0.baseAddress!,byteCount:$0.count) }
            k += 1
        }
    }
    /// A buffer for batches that never change.
    static func upload(_ batches: [DrawBatch],device: MTLDevice,label: String) throws -> (buffer: MTLBuffer?, draws: [InstancedDraw]) {
        let packed = pack(batches)
        guard packed.bytes>0 else { return (nil,[]) }
        guard let b = device.makeBuffer(length:packed.bytes,options:.storageModeShared) else { throw RangeError.message("Unable to upload \(label).") }
        b.label = label; write(batches,packed.draws,into:b)
        return (b,packed.draws)
    }
}

/// Per-frame instance buffers. One more than the frames in flight, so the CPU never writes one the GPU is reading.
final class InstanceRing {
    private let device: MTLDevice
    private var buffers: [MTLBuffer?]
    private var index = 0
    init(device: MTLDevice,framesInFlight: Int) {
        self.device = device; buffers = Array(repeating:nil,count:framesInFlight+1)
    }
    func upload(_ batches: [DrawBatch]) throws -> (buffer: MTLBuffer?, draws: [InstancedDraw]) {
        let packed = InstanceLayout.pack(batches)
        guard packed.bytes>0 else { return (nil,[]) }
        index = (index+1)%buffers.count
        if (buffers[index]?.length ?? 0)<packed.bytes {
            guard let b = device.makeBuffer(length:max(packed.bytes,1<<16),options:.storageModeShared) else { throw RangeError.message("Unable to allocate instance data.") }
            b.label = "Frame instances \(index)"; buffers[index] = b
        }
        let buffer = buffers[index]!
        InstanceLayout.write(batches,packed.draws,into:buffer)
        return (buffer,packed.draws)
    }
}

/// Every mesh uploaded once as a vertex buffer, indexed by `MeshID`.
final class MeshStore {
    private struct GPUMesh { let buffer: MTLBuffer; let vertexCount: Int }
    private let meshes: [GPUMesh?]
    init(device: MTLDevice,meshes source: [Mesh]) throws {
        meshes = try source.enumerated().map { (i,mesh) -> GPUMesh? in
            guard !mesh.vertices.isEmpty else { return nil }
            guard let b = device.makeBuffer(bytes:mesh.vertices,length:mesh.vertices.count*MemoryLayout<Vertex>.stride,options:.storageModeShared) else {
                throw RangeError.message("Unable to upload mesh \(i).")
            }
            b.label = "Mesh \(i)"
            return GPUMesh(buffer:b,vertexCount:mesh.vertices.count)
        }
    }
    /// Binds each mesh at vertex buffer 0 and its instances at buffer 2.
    @discardableResult
    func draw(_ draws: [InstancedDraw],from instances: MTLBuffer?,on e: MTLRenderCommandEncoder) -> RenderStats {
        var stats = RenderStats()
        guard let instances else { return stats }
        for d in draws {
            guard d.mesh>=0, d.mesh<meshes.count, let mesh = meshes[d.mesh] else { continue }
            e.setVertexBuffer(mesh.buffer,offset:0,index:0)
            e.setVertexBuffer(instances,offset:d.offset,index:2)
            e.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:mesh.vertexCount,instanceCount:d.count)
            stats.drawCalls += 1; stats.instances += d.count; stats.triangles += mesh.vertexCount/3*d.count
        }
        return stats
    }
}
