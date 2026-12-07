import Foundation
import Metal
import BTCore

public struct MaterialMaps {
    static let side = 256
    static let layerCount = 12
    public let color: MTLTexture
    public let surface: MTLTexture

    private static func data(_ name: String) throws -> Data {
        guard let url = Bundle.main.url(forResource:name, withExtension:"rgba", subdirectory:"Materials") else {
            throw RangeError.message("Missing material map: \(name)")
        }
        let bytes = try Data(contentsOf:url,options:.mappedIfSafe)
        guard bytes.count == side*side*4*layerCount else { throw RangeError.message("Invalid material map size: \(name)") }
        return bytes
    }

    public static func validateResources() throws {
        for name in ["Color","Surface"] { _ = try data(name) }
    }

    public init(device: MTLDevice, queue: MTLCommandQueue) throws {
        guard let cmd = queue.makeCommandBuffer(), let blit = cmd.makeBlitCommandEncoder() else {
            throw RangeError.message("Unable to upload material maps.")
        }
        func upload(_ name: String, _ format: MTLPixelFormat) throws -> MTLTexture {
            let bytes = try Self.data(name)
            let side = Self.side, layerBytes = side*side*4
            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:format,width:side,height:side,mipmapped:true)
            desc.textureType = .type2DArray
            desc.arrayLength = Self.layerCount
            desc.storageMode = .private
            desc.usage = .shaderRead
            guard let texture = device.makeTexture(descriptor:desc),
                  let buffer = bytes.withUnsafeBytes({ device.makeBuffer(bytes:$0.baseAddress!, length:$0.count, options:.storageModeShared) }) else {
                throw RangeError.message("Unable to allocate material map: \(name)")
            }
            texture.label = name
            for slice in 0..<Self.layerCount {
                blit.copy(from:buffer,sourceOffset:layerBytes*slice,sourceBytesPerRow:side*4,sourceBytesPerImage:layerBytes,
                          sourceSize:MTLSize(width:side,height:side,depth:1),to:texture,destinationSlice:slice,destinationLevel:0,destinationOrigin:MTLOrigin())
            }
            blit.generateMipmaps(for:texture)
            return texture
        }
        do {
            color = try upload("Color",.rgba8Unorm_srgb)
            surface = try upload("Surface",.rgba8Unorm)
        } catch { blit.endEncoding(); throw error }
        blit.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        if let error=cmd.error {throw error}
    }
}
