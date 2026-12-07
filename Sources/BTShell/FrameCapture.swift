import Cocoa
import Metal
import BTCore
import BTRender

/// Renders one frame into a readable texture and returns its pixels as RGBA bytes.
/// `encode` is handed the target and a command buffer, exactly as a window's drawable would be.
public func captureFrame(device: MTLDevice,queue: MTLCommandQueue,_ w: Int,_ h: Int,encode: (MTLTexture,MTLCommandBuffer) throws -> Void) throws -> [UInt8] {
    let target = try makeRenderTarget(device,.bgra8Unorm,w,h,[.renderTarget])
    let pitch = ((w*4+255)/256)*256
    guard let pixels = device.makeBuffer(length:pitch*h,options:.storageModeShared),
          let cmd = queue.makeCommandBuffer() else { throw RangeError.message("Cannot allocate frame readback.") }
    try encode(target,cmd)
    guard let copy = cmd.makeBlitCommandEncoder() else { throw RangeError.message("Cannot read rendered frame.") }
    copy.copy(from:target,sourceSlice:0,sourceLevel:0,sourceOrigin:MTLOrigin(),sourceSize:MTLSize(width:w,height:h,depth:1),to:pixels,destinationOffset:0,destinationBytesPerRow:pitch,destinationBytesPerImage:pitch*h)
    copy.endEncoding(); cmd.commit(); cmd.waitUntilCompleted()
    if let error = cmd.error { throw error }
    var rgba = [UInt8](repeating:255,count:w*h*4)
    let src = pixels.contents().assumingMemoryBound(to:UInt8.self)
    for y in 0..<h { for x in 0..<w {
        let a = y*pitch+x*4, b = (y*w+x)*4
        rgba[b] = src[a+2]; rgba[b+1] = src[a+1]; rgba[b+2] = src[a]
    }}
    return rgba
}

public func savePNG(_ rgba: [UInt8],_ w: Int,_ h: Int,_ url: URL) throws {
    guard let provider = CGDataProvider(data:Data(rgba) as CFData),
          let img = CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:w*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.last.rawValue),provider:provider,decode:nil,shouldInterpolate:false,intent:.defaultIntent),
          let data = NSBitmapImageRep(cgImage:img).representation(using:.png,properties:[:]) else { throw RangeError.message("Cannot encode PNG.") }
    try data.write(to:url,options:.atomic)
}

/// Pixels whose red, green or blue moved by more than 4 levels.
public func changedPixels(_ a: [UInt8],_ b: [UInt8]) -> Int {
    var count = 0
    for i in stride(from:0,to:min(a.count,b.count),by:4) {
        let r = abs(Int(a[i])-Int(b[i])), g = abs(Int(a[i+1])-Int(b[i+1])), bl = abs(Int(a[i+2])-Int(b[i+2]))
        if max(r,g,bl) > 4 { count += 1 }
    }
    return count
}
