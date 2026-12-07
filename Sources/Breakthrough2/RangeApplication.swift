import Cocoa
import MetalKit
import BTCore
import BTScene
import BTRender
import BTShell

final class RangeApplication: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    var window: NSWindow?
    var loop: RangeLoop?

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            guard let device = MTLCreateSystemDefaultDevice() else { throw RangeError.message("Breakthrough 2 needs a Metal-capable graphics device.") }
            // The renderer keeps the GPU copies; the CPU meshes go out of scope after upload.
            let range = TestRange()
            let renderer = try RangeRenderer(device: device, meshes: range.library.meshes, statics: range.staticBatches, lamp: range.lamp)
            let loop = RangeLoop(renderer: renderer, vehicle: range.vehicle); self.loop = loop
            let area = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
            let frame = NSRect(x: 0, y: 0, width: min(1280, area.width*0.90), height: min(800, area.height*0.86))
            let view = InputView(frame: frame, device: device); view.colorPixelFormat = .bgra8Unorm
            view.preferredFramesPerSecond = 60; view.delegate = loop; view.autoResizeDrawable = true
            view.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
            let overlay = DebugOverlay(); view.addSubview(overlay); loop.overlay = overlay
            let w = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = "Breakthrough 2"; w.contentView = view; w.minSize = NSSize(width: 560, height: 360)
            w.collectionBehavior = .fullScreenPrimary; w.center(); window = w
            makeMenus(); w.makeKeyAndOrderFront(nil); w.makeFirstResponder(view)
            NSApp.activate(ignoringOtherApps: true)
        } catch { NSApp.presentError(error); NSApp.terminate(nil) }
    }
    func makeMenus() {
        let main = NSMenu()
        func submenu(_ name: String) -> NSMenu {
            let item = NSMenuItem(), menu = NSMenu(title: name); item.submenu = menu; main.addItem(item); return menu
        }
        func add(_ menu: NSMenu,_ title: String,_ action: Selector,_ key: String,_ modifiers: NSEvent.ModifierFlags = [],tag: Int = 0) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers; item.tag = tag; item.target = self
        }
        let app = submenu("Breakthrough 2")
        app.addItem(withTitle: "Quit Breakthrough 2", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let weather = submenu("Weather")
        for p in Weather.allCases { add(weather, p.title, #selector(selectWeather(_:)), String(p.rawValue+1), tag: p.rawValue) }
        weather.addItem(.separator())
        add(weather, "Pause weather", #selector(togglePause(_:)), " ")
        let view = submenu("View")
        add(view, "Reset Camera", #selector(resetCamera(_:)), "c")
        add(view, "Debug Overlay", #selector(toggleOverlay(_:)), "`")
        view.addItem(.separator())
        let full = view.addItem(withTitle: "Toggle Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        full.keyEquivalentModifierMask = [.command, .control]
        NSApp.mainMenu = main
    }
    @objc func selectWeather(_ sender: NSMenuItem) { if let p = Weather(rawValue: sender.tag) { loop?.preset = p } }
    @objc func togglePause(_ sender: NSMenuItem) { loop?.paused.toggle() }
    @objc func resetCamera(_ sender: NSMenuItem) { loop?.resetCamera() }
    @objc func toggleOverlay(_ sender: NSMenuItem) { loop?.showsOverlay.toggle() }
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(selectWeather(_:)) { item.state = loop?.preset.rawValue == item.tag ? .on : .off }
        if item.action == #selector(togglePause(_:)) { item.title = loop?.paused == true ? "Resume weather" : "Pause weather" }
        if item.action == #selector(toggleOverlay(_:)) { item.state = loop?.showsOverlay == true ? .on : .off }
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
