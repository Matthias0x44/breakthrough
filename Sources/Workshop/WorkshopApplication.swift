import Cocoa
import MetalKit
import SwiftUI
import Combine
import BTCore
import BTScene
import BTRender
import BTShell

final class WorkshopApplication: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    var window: NSWindow?
    var loop: WorkshopLoop?
    let store = WorkshopStore()
    private var watchers: [AnyCancellable] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            guard let device = MTLCreateSystemDefaultDevice() else { throw RangeError.message("The workshop needs a Metal-capable graphics device.") }
            let scene = WorkshopScene()
            let renderer = try WorkshopRenderer(device:device,meshes:scene.library.meshes,casters:scene.casters,emitters:scene.emitters,lamps:scene.lamps)
            let loop = WorkshopLoop(renderer:renderer,store:store); self.loop = loop
            let area = NSScreen.main?.visibleFrame.size ?? NSSize(width:1440,height:900)
            let frame = NSRect(x:0,y:0,width:min(1440,area.width*0.92),height:min(900,area.height*0.9))

            let view = CutoutView(frame:frame,device:device)
            view.install(store)
            view.colorPixelFormat = .bgra8Unorm; view.colorspace = CGColorSpace(name:CGColorSpace.sRGB)
            view.preferredFramesPerSecond = 60; view.autoResizeDrawable = true; view.delegate = loop
            let overlay = DebugOverlay(); overlay.isHidden = true
            overlay.placement = { c,s in NSPoint(x:(c.width-s.width)/2,y:16) }
            view.addSubview(overlay); loop.overlay = overlay
            loop.coveredInsets = { [store] in
                let w = Theme.panelWidth, m = Theme.margin
                return (m+(store.partsOpen ? w.parts : w.rail),m+(store.parametersOpen ? w.parameters : w.rail))
            }

            let w = NSWindow(contentRect:frame,styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
            w.title = "Breakthrough 2 Workshop"
            w.titleVisibility = .hidden; w.titlebarAppearsTransparent = true
            w.backgroundColor = .black
            w.minSize = NSSize(width:980,height:620)
            w.collectionBehavior = .fullScreenPrimary
            w.contentView = NSHostingView(rootView:WorkshopRoot(store:store,viewport:ViewportView(view:view)))
            w.delegate = self; w.center(); window = w
            makeMenus()
            w.makeKeyAndOrderFront(nil); w.makeFirstResponder(view)
            placeWindowButtons()
            watchers.append(store.objectWillChange.receive(on:RunLoop.main).sink { [weak self] in
                guard let self else { return }
                self.window?.isDocumentEdited = self.store.isDirty
            })
            NSApp.activate(ignoringOtherApps:true)
        } catch { NSApp.presentError(error); NSApp.terminate(nil) }
    }

    /// Centres the close, minimise and zoom buttons on the top bar rather than the shorter title bar.
    func placeWindowButtons() {
        guard let w = window, !w.styleMask.contains(.fullScreen) else { return }
        for kind in [NSWindow.ButtonType.closeButton,.miniaturizeButton,.zoomButton] {
            guard let b = w.standardWindowButton(kind), let bar = b.superview else { continue }
            let centreFromTop = min(TopBar.height/2,bar.bounds.height-b.frame.height/2)
            let y = bar.isFlipped ? centreFromTop-b.frame.height/2 : bar.bounds.height-centreFromTop-b.frame.height/2
            b.setFrameOrigin(NSPoint(x:b.frame.origin.x,y:y))
        }
    }
    func windowDidResize(_ notification: Notification) { placeWindowButtons() }
    func windowDidBecomeKey(_ notification: Notification) { placeWindowButtons() }
    func windowDidResignKey(_ notification: Notification) { placeWindowButtons() }
    func windowDidExitFullScreen(_ notification: Notification) { placeWindowButtons() }

    func windowShouldClose(_ sender: NSWindow) -> Bool { store.resolveUnsaved(before:"closing the workshop") }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        store.resolveUnsaved(before:"quitting") ? .terminateNow : .terminateCancel
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    // MARK: Menus

    func makeMenus() {
        let main = NSMenu()
        func submenu(_ name: String) -> NSMenu {
            let item = NSMenuItem(), menu = NSMenu(title:name); item.submenu = menu; main.addItem(item); return menu
        }
        func add(_ menu: NSMenu,_ title: String,_ action: Selector,_ key: String,_ modifiers: NSEvent.ModifierFlags = .command,target: AnyObject? = nil) {
            let item = menu.addItem(withTitle:title,action:action,keyEquivalent:key)
            item.keyEquivalentModifierMask = modifiers; item.target = target
        }
        let app = submenu("Breakthrough 2 Workshop")
        add(app,"Hide Breakthrough 2 Workshop",#selector(NSApplication.hide(_:)),"h")
        add(app,"Hide Others",#selector(NSApplication.hideOtherApplications(_:)),"h",[.command,.option])
        app.addItem(.separator())
        add(app,"Quit Breakthrough 2 Workshop",#selector(NSApplication.terminate(_:)),"q")

        let file = submenu("File")
        add(file,"New Design",#selector(newDesign(_:)),"n",target:self)
        add(file,"Design Library…",#selector(openLibrary(_:)),"o",target:self)
        file.addItem(.separator())
        add(file,"Save",#selector(save(_:)),"s",target:self)
        file.addItem(.separator())
        add(file,"Close Window",#selector(NSWindow.performClose(_:)),"w")

        let edit = submenu("Edit")
        add(edit,"Undo",Selector(("undo:")),"z")
        add(edit,"Redo",Selector(("redo:")),"z",[.command,.shift])
        edit.addItem(.separator())
        add(edit,"Cut",#selector(NSText.cut(_:)),"x")
        add(edit,"Copy",#selector(NSText.copy(_:)),"c")
        add(edit,"Paste",#selector(NSText.paste(_:)),"v")
        add(edit,"Select All",#selector(NSText.selectAll(_:)),"a")

        let view = submenu("View")
        add(view,"Parts Library",#selector(toggleParts(_:)),"[",target:self)
        add(view,"Parameters",#selector(toggleParameters(_:)),"]",target:self)
        view.addItem(.separator())
        add(view,"Reset Camera",#selector(resetCamera(_:)),"0",target:self)
        add(view,"Performance Overlay",#selector(toggleOverlay(_:)),"p",[.command,.option],target:self)
        view.addItem(.separator())
        add(view,"Toggle Full Screen",#selector(NSWindow.toggleFullScreen(_:)),"f",[.command,.control])

        let windowMenu = submenu("Window")
        add(windowMenu,"Minimize",#selector(NSWindow.performMiniaturize(_:)),"m")
        add(windowMenu,"Zoom",#selector(NSWindow.performZoom(_:)),"")
        NSApp.windowsMenu = windowMenu
        NSApp.mainMenu = main
    }
    @objc func newDesign(_ sender: Any?) { store.newDesign() }
    @objc func openLibrary(_ sender: Any?) { store.openLibrary() }
    @objc func save(_ sender: Any?) { store.save() }
    @objc func toggleParts(_ sender: Any?) { withAnimation(.spring(response:0.3,dampingFraction:0.88)) { store.partsOpen.toggle() } }
    @objc func toggleParameters(_ sender: Any?) { withAnimation(.spring(response:0.3,dampingFraction:0.88)) { store.parametersOpen.toggle() } }
    @objc func resetCamera(_ sender: Any?) { loop?.resetCamera() }
    @objc func toggleOverlay(_ sender: Any?) { loop?.showsOverlay.toggle() }
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(toggleParts(_:)): item.state = store.partsOpen ? .on : .off
        case #selector(toggleParameters(_:)): item.state = store.parametersOpen ? .on : .off
        case #selector(toggleOverlay(_:)): item.state = loop?.showsOverlay == true ? .on : .off
        default: break
        }
        return true
    }
}
