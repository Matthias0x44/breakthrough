import Cocoa
import MetalKit
import SwiftUI
import BTCore
import BTDesign
import BTScene
import BTRender
import BTShell

/// The orbiting camera, kept inside the hall.
struct WorkshopCamera {
    static let fieldOfView: Float = .pi*50/180
    static let homeView = Camera(eye:V3(7.8,5.1,8.6),target:V3(0,1.05,0))
    static let distances: ClosedRange<Float> = 2.5...30
    var orbit = OrbitCamera(homeView)

    mutating func apply(_ p: PointerInput) {
        orbit.orbit(yaw:-p.orbit.x*0.006,pitch:p.orbit.y*0.005)
        orbit.pan(right:-p.pan.x*0.0016,up:p.pan.y*0.0016)
        orbit.zoom(p.zoom)
        orbit.distance = min(max(orbit.distance,Self.distances.lowerBound),Self.distances.upperBound)
        let room = WorkshopHall.interior
        orbit.target = simd_clamp(orbit.target,V3(room.min.x+1,0.3,room.min.z+1),V3(room.max.x-1,6,room.max.z-1))
    }
    /// Highest eye position: under the pendant lamps, so a shade never fills the view.
    static let eyeCeiling: Float = 6.1
    /// The view, with the eye held inside the walls and under the lamps.
    func camera(lensShift: Float) -> Camera {
        var c = orbit.camera
        let room = WorkshopHall.interior
        c.eye = simd_clamp(c.eye,room.min,V3(room.max.x,Self.eyeCeiling,room.max.z))
        c.fieldOfView = Self.fieldOfView
        c.lensShift = SIMD2(lensShift,0)
        return c
    }
}

/// Draws the hall every display frame and turns pointer input into camera moves.
final class WorkshopLoop: NSObject, MTKViewDelegate {
    let renderer: WorkshopRenderer
    var camera = WorkshopCamera()
    /// Widths in points that the side panels cover, so the bay stays centred in the open part of the view.
    var coveredInsets: () -> (left: CGFloat, right: CGFloat) = { (0,0) }
    var showsOverlay = false { didSet { overlay?.isHidden = !showsOverlay } }
    weak var overlay: DebugOverlay?

    private let started = CACurrentMediaTime()
    private var lastTime = CACurrentMediaTime(), lensShift: Float = 0
    private let inflight = DispatchSemaphore(value:WorkshopRenderer.framesInFlight)
    private var frameInterval = 1.0/60, encodeTime = 0.0, gpuTime = 0.0, lastReadout = 0.0

    let store: WorkshopStore
    private var lastCutaway=false
    private var lastDesign:VehicleDesign?
    init(renderer: WorkshopRenderer,store:WorkshopStore) { self.renderer = renderer; self.store=store }
    private func syncVehicle() throws {
        let d=store.design
        guard lastDesign != d || lastCutaway != store.cutaway else {return}
        if lastDesign?.runningGear != d.runningGear || lastDesign?.hull != d.hull ||
            lastDesign?.powertrain.finalDrive.sprocketDiameter != d.powertrain.finalDrive.sprocketDiameter {
            try renderer.updateBench(.runningGear,mesh:BenchVehicle.gear(d))
        }
        if lastCutaway != store.cutaway || lastDesign?.hull != d.hull || lastDesign?.runningGear != d.runningGear ||
            lastDesign?.turret != d.turret || lastDesign?.additionalTurrets != d.additionalTurrets {
            try renderer.updateBench(.body,mesh:BenchVehicle.body(d,cutaway:store.cutaway))
        }
        lastCutaway=store.cutaway
        lastDesign=d
    }
    func resetCamera() { camera = WorkshopCamera() }

    func draw(in view: MTKView) {
        guard let view = view as? InputView else { return }
        let now = CACurrentMediaTime(), elapsed = now-lastTime; lastTime = now
        frameInterval += (min(elapsed,0.25)-frameInterval)*0.1
        view.releaseKeysIfInactive()
        camera.apply(view.takePointer())
        let insets = coveredInsets(), width = max(1,view.bounds.width)
        let target = Float((insets.left-insets.right)/width)
        lensShift += (target-lensShift)*(1-exp(-Float(min(elapsed,0.1))*12))

        guard view.drawableSize.width>0, view.drawableSize.height>0, inflight.wait(timeout:.now()) == .success else { return }
        guard let drawable = view.currentDrawable, let cmd = renderer.queue.makeCommandBuffer() else { inflight.signal(); return }
        let begin = CACurrentMediaTime()
        do {
            try syncVehicle()
            (view as? CutoutView)?.update(camera:camera.camera(lensShift:lensShift))
            let frame = WorkshopFrameInput(time:Float(now-started),camera:camera.camera(lensShift:lensShift))
            try renderer.encode(to:drawable.texture,on:cmd,frame:frame)
        } catch { inflight.signal(); view.isPaused = true; NSApp.presentError(error); return }
        encodeTime += (CACurrentMediaTime()-begin-encodeTime)*0.1
        cmd.addCompletedHandler { [weak self, inflight] buffer in
            inflight.signal()
            let gpu = buffer.gpuEndTime-buffer.gpuStartTime
            DispatchQueue.main.async {
                if let error = buffer.error { view.isPaused = true; NSApp.presentError(error) }
                else if let self { self.gpuTime += (gpu-self.gpuTime)*0.1 }
            }
        }
        cmd.present(drawable); cmd.commit()
        if showsOverlay, now-lastReadout>0.2 {
            lastReadout = now
            func ms(_ s: Double) -> String { String(format:"%5.2f",s*1000) }
            let s = renderer.stats, o = camera.orbit
            overlay?.show("""
            frame \(ms(frameInterval)) ms  \(Int((1/frameInterval).rounded())) fps
            cpu   \(ms(encodeTime)) ms  gpu \(ms(gpuTime)) ms
            draws \(s.drawCalls)  triangles \(s.triangles.formatted())
            camera \(String(format:"%4.1f",o.distance)) m  target \(String(format:"%.1f, %.1f, %.1f",o.target.x,o.target.y,o.target.z))
            """)
        }
    }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
}

/// Hosts the Metal view inside the SwiftUI layout. The view and its frame loop are made once, by the app.
struct ViewportView: NSViewRepresentable {
    let view: InputView
    func makeNSView(context: Context) -> InputView { view }
    func updateNSView(_ nsView: InputView, context: Context) {}
}

/// Empty parts of the top bar move the window, as a title bar would. Double-click zooms it.
struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { window?.performZoom(nil) } else { window?.performDrag(with:event) }
        }
    }
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
