import Metal
import simd
import BTCore

/// Per-frame constants. The layout matches `WorkshopFrame` in Workshop.metal (384 bytes).
public struct WorkshopFrame {
    public var vp, inverseVP, sunVP: M4
    public var eyeTime, viewport, sun, haze: V4
    public var lamps: (V4,V4,V4,V4,V4,V4,V4,V4)
}

public struct WorkshopFrameInput {
    public var time: Float
    public var camera: Camera
    /// Parts that move or change, drawn into the sun's depth map and the scene every frame. None yet.
    public var batches: [DrawBatch]
    public init(time: Float, camera: Camera, batches: [DrawBatch] = []) { self.time = time; self.camera = camera; self.batches = batches }
}

/// The assembly hall: sunlight through the roof and windows, pendant lamps over the bay, dust in the air.
public final class WorkshopRenderer {
    public static let framesInFlight = 2
    /// Direction towards the low winter sun: from the door end, over the near wall.
    public static let sunDirection = unit(V3(0.42,0.62,0.66))
    public let device: MTLDevice, queue: MTLCommandQueue
    public private(set) var stats = RenderStats()
    /// Overall brightness before tone mapping.
    public var exposure: Float = 1.25

    private let lamps: [V3]
    private let meshes: MeshStore
    private let casters, emitters: (buffer: MTLBuffer?, draws: [InstancedDraw])
    public enum BenchPart: Int, CaseIterable { case runningGear, body, engine, drivetrain, shaft }
    private var bench: [BenchPart: MeshStore] = [:]
    private let benchInstance: MTLBuffer?
    private let benchDraw = [InstancedDraw(mesh:0,offset:0,count:1)]
    /// Replaced buffers stay alive for commands already submitted to Metal.
    public func updateBench(_ part: BenchPart,mesh: Mesh) throws {
        bench[part] = try MeshStore(device:device,meshes:[mesh])
        hasStaticShadow = false
    }
    private func drawBench(on e: MTLRenderCommandEncoder) -> RenderStats {
        var total = RenderStats()
        for part in BenchPart.allCases {
            if let mesh=bench[part] { total += mesh.draw(benchDraw,from:benchInstance,on:e) }
        }
        return total
    }
    private let ring: InstanceRing
    private let world, shadow, dust, volume, resolve, upscale: MTLRenderPipelineState
    private let opaqueDepth, particleDepth: MTLDepthStencilState
    private let materials: MaterialMaps
    private let staticShadow, shadowMap: MTLTexture
    private var colorTarget, depthTarget, airTarget, imageTarget: MTLTexture?
    private var hasStaticShadow = false
    static let shadowSize = 2048, motes = 10000

    public init(device: MTLDevice, meshes source: [Mesh], casters: [DrawBatch], emitters: [DrawBatch], lamps: [V3]) throws {
        self.device = device; self.lamps = Array(lamps.prefix(8))
        guard let q = device.makeCommandQueue() else { throw RangeError.message("Unable to create the Metal command queue.") }; queue = q
        materials = try MaterialMaps(device:device,queue:q)
        meshes = try MeshStore(device:device,meshes:source)
        self.casters = try InstanceLayout.upload(casters,device:device,label:"Hall instances")
        self.emitters = try InstanceLayout.upload(emitters,device:device,label:"Daylight and lamp instances")
        benchInstance = try InstanceLayout.upload([DrawBatch(mesh:0,instances:[Instance(model:.identity)])],device:device,label:"Workshop vehicle").buffer
        ring = InstanceRing(device:device,framesInFlight:Self.framesInFlight)
        let lib = try shaderLibrary(device,"Workshop")
        world = try makePipeline(device,lib,vertex:"workshopVertex",fragment:"workshopFragment",color:.rgba16Float,depth:true)
        shadow = try makePipeline(device,lib,vertex:"workshopShadowVertex",fragment:nil,color:.invalid,depth:true)
        dust = try makePipeline(device,lib,vertex:"dustVertex",fragment:"dustFragment",color:.rgba16Float,depth:true,blend:.additive)
        volume = try makePipeline(device,lib,vertex:"screenVertex",fragment:"volumeFragment",color:.rgba16Float,depth:false)
        resolve = try makePipeline(device,lib,vertex:"screenVertex",fragment:"resolveFragment",color:.bgra8Unorm,depth:false)
        upscale = try makePipeline(device,lib,vertex:"screenVertex",fragment:"upscaleFragment",color:.bgra8Unorm,depth:false)
        opaqueDepth = try makeDepthState(device,write:true); particleDepth = try makeDepthState(device,write:false)
        staticShadow = try makeRenderTarget(device,.depth32Float,Self.shadowSize,Self.shadowSize,[.renderTarget,.shaderRead])
        shadowMap = try makeRenderTarget(device,.depth32Float,Self.shadowSize,Self.shadowSize,[.renderTarget,.shaderRead])
        staticShadow.label = "Static sun depth"; shadowMap.label = "Sun depth"
    }

    public func uniforms(_ width: Int,_ height: Int,camera: Camera,time: Float) -> WorkshopFrame {
        let vp = camera.viewProjection(aspect:Float(width)/Float(height))
        let target = V3(0,4,0), ortho = M4(diagonal:V4(1/30.0,1/30.0,-1/110.0,1))
        var l = lamps.map { V4($0,15) }
        while l.count < 8 { l.append(V4(0,-100,0,0)) }
        return WorkshopFrame(vp:vp,inverseVP:vp.inverse,sunVP:ortho*lookAt(target+Self.sunDirection*60,target),
                             eyeTime:V4(camera.eye,time),viewport:V4(Float(width),Float(height),0,0),
                             sun:V4(Self.sunDirection,3.4),haze:V4(0.007,1.5,0.6,exposure),
                             lamps:(l[0],l[1],l[2],l[3],l[4],l[5],l[6],l[7]))
    }

    public func encode(to output: MTLTexture,on cmd: MTLCommandBuffer,frame input: WorkshopFrameInput) throws {
        let scale = min(1,min(1024.0/Double(output.width),720.0/Double(output.height)))
        let w = max(1,Int((Double(output.width)*scale).rounded())), h = max(1,Int((Double(output.height)*scale).rounded()))
        if colorTarget?.width != w || colorTarget?.height != h {
            colorTarget = try makeRenderTarget(device,.rgba16Float,w,h,[.renderTarget,.shaderRead])
            depthTarget = try makeRenderTarget(device,.depth32Float,w,h,[.renderTarget,.shaderRead])
            // The air is smooth enough to march at half resolution and filter back up.
            airTarget = try makeRenderTarget(device,.rgba16Float,max(1,w/2),max(1,h/2),[.renderTarget,.shaderRead])
            imageTarget = try makeRenderTarget(device,.bgra8Unorm,w,h,[.renderTarget,.shaderRead])
        }
        var f = uniforms(w,h,camera:input.camera,time:input.time)
        let stride = MemoryLayout<WorkshopFrame>.stride
        func encoder(_ desc: MTLRenderPassDescriptor,_ label: String) throws -> MTLRenderCommandEncoder {
            guard let e = cmd.makeRenderCommandEncoder(descriptor:desc) else { throw RangeError.message("Cannot encode \(label).") }; e.label = label; return e
        }
        let moving = try ring.upload(input.batches)
        func sunPass(_ texture: MTLTexture,keep: Bool,_ label: String,_ draws: [InstancedDraw],_ instances: MTLBuffer?) throws {
            let desc = MTLRenderPassDescriptor()
            desc.depthAttachment.texture = texture; desc.depthAttachment.clearDepth = 1
            desc.depthAttachment.loadAction = keep ? .load : .clear; desc.depthAttachment.storeAction = .store
            let e = try encoder(desc,label)
            e.setRenderPipelineState(shadow); e.setDepthStencilState(opaqueDepth); e.setDepthBias(0.002,slopeScale:1.5,clamp:0.004)
            e.setVertexBytes(&f,length:stride,index:1)
            meshes.draw(draws,from:instances,on:e)
            if !keep { _ = drawBench(on:e) }; e.endEncoding()
        }
        if !hasStaticShadow { try sunPass(staticShadow,keep:false,"Static sun depth",casters.draws,casters.buffer) }
        var sunDepth = staticShadow
        if !moving.draws.isEmpty {
            guard let blit = cmd.makeBlitCommandEncoder() else { throw RangeError.message("Cannot copy the static sun depth.") }
            blit.label = "Reuse static sun depth"; blit.copy(from:staticShadow,to:shadowMap); blit.endEncoding()
            try sunPass(shadowMap,keep:true,"Moving parts sun depth",moving.draws,moving.buffer)
            sunDepth = shadowMap
        }

        let scene = MTLRenderPassDescriptor()
        scene.colorAttachments[0].texture = colorTarget; scene.colorAttachments[0].loadAction = .clear
        scene.colorAttachments[0].clearColor = MTLClearColor(red:0.02,green:0.02,blue:0.022,alpha:1); scene.colorAttachments[0].storeAction = .store
        scene.depthAttachment.texture = depthTarget; scene.depthAttachment.clearDepth = 1
        scene.depthAttachment.loadAction = .clear; scene.depthAttachment.storeAction = .store
        let e = try encoder(scene,"Hall surfaces and dust")
        e.setRenderPipelineState(world); e.setDepthStencilState(opaqueDepth)
        e.setVertexBytes(&f,length:stride,index:1); e.setFragmentBytes(&f,length:stride,index:1)
        e.setFragmentTexture(sunDepth,index:0); e.setFragmentTexture(materials.color,index:1); e.setFragmentTexture(materials.surface,index:2)
        var counted = meshes.draw(casters.draws,from:casters.buffer,on:e)
        counted += meshes.draw(emitters.draws,from:emitters.buffer,on:e)
        counted += meshes.draw(moving.draws,from:moving.buffer,on:e)
        counted += drawBench(on:e)
        stats = counted
        e.setRenderPipelineState(dust); e.setDepthStencilState(particleDepth)
        e.setVertexBytes(&f,length:stride,index:0); e.setVertexTexture(sunDepth,index:0)
        e.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:6,instanceCount:Self.motes); e.endEncoding()

        let air = MTLRenderPassDescriptor()
        air.colorAttachments[0].texture = airTarget; air.colorAttachments[0].loadAction = .dontCare; air.colorAttachments[0].storeAction = .store
        let a = try encoder(air,"Sun shafts and lamp glow, half resolution")
        a.setRenderPipelineState(volume); a.setFragmentBytes(&f,length:stride,index:0)
        a.setFragmentTexture(depthTarget,index:0); a.setFragmentTexture(sunDepth,index:1)
        a.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3); a.endEncoding()

        let image = MTLRenderPassDescriptor()
        image.colorAttachments[0].texture = imageTarget; image.colorAttachments[0].loadAction = .dontCare; image.colorAttachments[0].storeAction = .store
        let r = try encoder(image,"Air over surfaces, glare, exposure and film")
        r.setRenderPipelineState(resolve); r.setFragmentBytes(&f,length:stride,index:0)
        r.setFragmentTexture(colorTarget,index:0); r.setFragmentTexture(airTarget,index:1)
        r.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3); r.endEncoding()

        let post = MTLRenderPassDescriptor(); post.colorAttachments[0].texture = output
        post.colorAttachments[0].loadAction = .dontCare; post.colorAttachments[0].storeAction = .store
        let p = try encoder(post,"Pixel resolve")
        p.setRenderPipelineState(upscale); p.setFragmentTexture(imageTarget,index:0)
        p.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3); p.endEncoding()
        hasStaticShadow = true
    }
}
