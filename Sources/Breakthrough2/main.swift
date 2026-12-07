import Cocoa
import Metal
import BTCore
import BTScene
import BTRender

let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first=="--verify" || arguments.first=="--check-scene" {
    do {
        let range = TestRange()
        try checkScene(range)
        let drawn = (range.staticBatches+range.vehicle.drawBatches()).reduce(0) { $0+range.library[$1.mesh].triangleCount*$1.instances.count }
        print("PASS • \(drawn) triangles, buffer layouts, camera framing, articulation and fixed-step simulation")
        if arguments.first=="--verify" {
            guard arguments.count==2 else { throw RangeError.message("Usage: Breakthrough2 --verify OUTPUT_DIRECTORY") }
            guard let device = MTLCreateSystemDefaultDevice() else { throw RangeError.message("No Metal device is available for frame verification.") }
            let renderer = try RangeRenderer(device:device,meshes:range.library.meshes,statics:range.staticBatches,lamp:range.lamp)
            try verifyGPU(renderer,range.vehicle,URL(fileURLWithPath:arguments[1],isDirectory:true))
        }
    } catch { fputs("\(error.localizedDescription)\n",stderr); exit(1) }
} else {
    let app = NSApplication.shared, delegate = RangeApplication()
    app.setActivationPolicy(.regular); app.delegate = delegate; app.run()
}
