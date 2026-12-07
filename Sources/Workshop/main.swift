import Cocoa
import Metal
import BTCore

// breakthrough-2-workshop            opens the workshop
// breakthrough-2-workshop --check    checks the design model, parts catalogue and hall without a window
// breakthrough-2-workshop --verify DIR   also renders reference frames of the hall into DIR
let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first == "--check" || arguments.first == "--verify" {
    do {
        print("PASS • "+(try checkWorkshop()))
        if arguments.first == "--verify" {
            guard arguments.count == 2 else { throw RangeError.message("Usage: breakthrough-2-workshop --verify OUTPUT_DIRECTORY") }
            print("PASS • "+(try verifyWorkshopFrames(URL(fileURLWithPath:arguments[1],isDirectory:true))))
        }
    } catch { fputs("\(error.localizedDescription)\n",stderr); exit(1) }
} else {
    let app = NSApplication.shared, delegate = WorkshopApplication()
    app.setActivationPolicy(.regular); app.delegate = delegate; app.run()
}
