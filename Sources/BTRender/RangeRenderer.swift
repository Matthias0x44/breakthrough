import Metal
import QuartzCore
import simd
import BTCore

public enum Weather: Int, CaseIterable {
    case snowfall, sleet, clearing
    public var title: String { ["Snowfall","Windblown sleet","Clearing sky"][rawValue] }
    // Particle opacity, extinction per metre, clear-sky fraction, sleet fraction.
    public var state: V4 { [V4(0.94,0.016,0,0),V4(0.82,0.023,0.02,1),V4(0.04,0.006,1,0)][rawValue] }
}

/// Per-frame constants. The layout matches `Frame` in Range.metal (256-byte stride).
public struct Frame {
    public var vp, inverseVP, sunVP: M4
    public var eyeTime, viewport, weather, lamp: V4
}

/// What changes from frame to frame. The static range is supplied once, when the renderer is made.
public struct FrameInput {
    public var time: Float
    public var weather: V4
    public var camera: Camera
    /// Moving parts, drawn into the sun's shadow map and the scene every frame.
    public var batches: [DrawBatch]
    public init(time: Float, weather: V4, camera: Camera, batches: [DrawBatch]) {
        self.time = time; self.weather = weather; self.camera = camera; self.batches = batches
    }
}

/// The outdoor proving ground: snow, sky, weather and a sodium range lamp.
public final class RangeRenderer {
    /// How many frames the caller may encode before the GPU finishes the oldest one.
    public static let framesInFlight = 2
    public let device: MTLDevice, queue: MTLCommandQueue
    /// Counts for the scene pass of the last encoded frame.
    public private(set) var stats = RenderStats()

    private let lamp: V3
    private let meshes: MeshStore
    private let statics: (buffer: MTLBuffer?, draws: [InstancedDraw])
    private let ring: InstanceRing
    private let sky, world, shadow, snow, finish: MTLRenderPipelineState
    private let opaqueDepth, particleDepth: MTLDepthStencilState
    private let materials: MaterialMaps
    // Sun depth of the static range is drawn once. Each frame copies it and adds the moving parts.
    private let staticShadow, shadowMap: MTLTexture
    private var colorTarget: MTLTexture?, depthTarget: MTLTexture?
    private var hasStaticShadow = false

    public init(device: MTLDevice, meshes source: [Mesh], statics: [DrawBatch], lamp: V3) throws {
        self.device = device; self.lamp = lamp
        guard let q = device.makeCommandQueue() else { throw RangeError.message("Unable to create the Metal command queue.") }; queue = q
        materials = try MaterialMaps(device:device,queue:q)
        meshes = try MeshStore(device:device,meshes:source)
        self.statics = try InstanceLayout.upload(statics,device:device,label:"Static instances")
        ring = InstanceRing(device:device,framesInFlight:Self.framesInFlight)
        let lib = try shaderLibrary(device,"Range")
        sky = try makePipeline(device,lib,vertex:"screenVertex",fragment:"skyFragment",color:.rgba16Float,depth:true)
        world = try makePipeline(device,lib,vertex:"worldVertex",fragment:"worldFragment",color:.rgba16Float,depth:true)
        shadow = try makePipeline(device,lib,vertex:"shadowVertex",fragment:nil,color:.invalid,depth:true)
        snow = try makePipeline(device,lib,vertex:"snowVertex",fragment:"snowFragment",color:.rgba16Float,depth:true,blend:.alpha)
        finish = try makePipeline(device,lib,vertex:"screenVertex",fragment:"finishFragment",color:.bgra8Unorm,depth:false)
        opaqueDepth = try makeDepthState(device,write:true); particleDepth = try makeDepthState(device,write:false)
        staticShadow = try makeRenderTarget(device,.depth32Float,1536,1536,[.renderTarget,.shaderRead])
        shadowMap = try makeRenderTarget(device,.depth32Float,1536,1536,[.renderTarget,.shaderRead])
        staticShadow.label = "Static sun depth"; shadowMap.label = "Sun depth"
    }
    public static func uniforms(_ width: Int,_ height: Int,camera: Camera,time: Float,weather: V4,lamp: V3) -> Frame {
        let aspect = Float(width)/Float(height), vp = camera.viewProjection(aspect:aspect)
        let sun = unit(V3(-0.58,0.74,0.42)), target = V3(0,0,-5)
        let ortho = M4(diagonal:V4(1/32.0,1/32.0,-1/110.0,1))
        return Frame(vp:vp,inverseVP:vp.inverse,sunVP:ortho*lookAt(target+sun*52,target),eyeTime:V4(camera.eye,time),
                     viewport:V4(Float(width),Float(height),0,0),weather:weather,lamp:V4(lamp,1))
    }

    public func encode(to output: MTLTexture,on cmd: MTLCommandBuffer,frame input: FrameInput) throws {
        let scale = min(1,min(1024.0/Double(output.width),720.0/Double(output.height)))
        let w = max(1,Int((Double(output.width)*scale).rounded())), h = max(1,Int((Double(output.height)*scale).rounded()))
        if colorTarget?.width != w || colorTarget?.height != h {
            colorTarget = try makeRenderTarget(device,.rgba16Float,w,h,[.renderTarget,.shaderRead])
            depthTarget = try makeRenderTarget(device,.depth32Float,w,h,.renderTarget)
        }
        var f = Self.uniforms(w,h,camera:input.camera,time:input.time,weather:input.weather,lamp:lamp)
        let stride = MemoryLayout<Frame>.stride
        func encoder(_ desc: MTLRenderPassDescriptor,_ label: String) throws -> MTLRenderCommandEncoder {
            guard let e = cmd.makeRenderCommandEncoder(descriptor:desc) else { throw RangeError.message("Cannot encode \(label).") }; e.label = label; return e
        }
        let moving = try ring.upload(input.batches)
        func sunPass(_ texture: MTLTexture,keep: Bool,_ label: String,_ draws: [InstancedDraw],_ instances: MTLBuffer?) throws {
            let desc = MTLRenderPassDescriptor()
            desc.depthAttachment.texture = texture; desc.depthAttachment.clearDepth = 1
            desc.depthAttachment.loadAction = keep ? .load : .clear; desc.depthAttachment.storeAction = .store
            let e = try encoder(desc,label)
            e.setRenderPipelineState(shadow); e.setDepthStencilState(opaqueDepth); e.setDepthBias(0.002,slopeScale:1,clamp:0.004)
            e.setVertexBytes(&f,length:stride,index:1)
            meshes.draw(draws,from:instances,on:e); e.endEncoding()
        }
        if !hasStaticShadow { try sunPass(staticShadow,keep:false,"Static sun depth",statics.draws,statics.buffer) }
        var sunDepth = staticShadow
        if !moving.draws.isEmpty {
            guard let blit = cmd.makeBlitCommandEncoder() else { throw RangeError.message("Cannot copy the static sun depth.") }
            blit.label = "Reuse static sun depth"; blit.copy(from:staticShadow,to:shadowMap); blit.endEncoding()
            try sunPass(shadowMap,keep:true,"Moving parts sun depth",moving.draws,moving.buffer)
            sunDepth = shadowMap
        }
        let scene = MTLRenderPassDescriptor()
        scene.colorAttachments[0].texture = colorTarget; scene.colorAttachments[0].loadAction = .dontCare; scene.colorAttachments[0].storeAction = .store
        scene.depthAttachment.texture = depthTarget; scene.depthAttachment.clearDepth = 1
        scene.depthAttachment.loadAction = .clear; scene.depthAttachment.storeAction = .dontCare
        let e = try encoder(scene,"Sky, range, moving parts and depth-tested precipitation")
        e.setRenderPipelineState(sky); e.setFragmentBytes(&f,length:stride,index:0)
        e.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
        e.setRenderPipelineState(world); e.setDepthStencilState(opaqueDepth)
        e.setVertexBytes(&f,length:stride,index:1)
        e.setFragmentBytes(&f,length:stride,index:1); e.setFragmentTexture(sunDepth,index:0)
        e.setFragmentTexture(materials.color,index:1); e.setFragmentTexture(materials.surface,index:2)
        var counted = meshes.draw(statics.draws,from:statics.buffer,on:e)
        counted += meshes.draw(moving.draws,from:moving.buffer,on:e)
        stats = counted
        e.setRenderPipelineState(snow); e.setDepthStencilState(particleDepth); e.setVertexBytes(&f,length:stride,index:0)
        e.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:6,instanceCount:12500); e.endEncoding()
        let post = MTLRenderPassDescriptor(); post.colorAttachments[0].texture = output
        post.colorAttachments[0].loadAction = .dontCare; post.colorAttachments[0].storeAction = .store
        let p = try encoder(post,"Optical scatter, bloom, film and pixel resolve")
        p.setRenderPipelineState(finish); p.setFragmentTexture(colorTarget,index:0); p.setFragmentBytes(&f,length:stride,index:0)
        p.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3); p.endEncoding()
        hasStaticShadow = true
    }
}
