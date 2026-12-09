import Cocoa
import MetalKit
import SwiftUI
import BTCore
import BTDesign
import BTScene
import BTRender
import BTShell

/// A selected part the orbit centres on: its middle and how far it reaches from there. Parts inside the hull are seen from
/// high enough to look over the hull sides.
struct CameraFocus: Equatable {
    enum Key: Equatable { case part(Component), mount(Int) }
    let key: Key, centre: V3, radius: Float, inside: Bool

    /// The fitted power-train part or the cutout, or nil when neither is selected. The steering's focus leaves out the
    /// driver's seat behind it.
    static func of(_ d: VehicleDesign,part: Component?,mount: Int?) -> CameraFocus? {
        if let part, d.powertrain.isFitted(part) {
            let boxes: [EngineBox]
            if part == .engine {
                let placed = d.enginePlacement
                boxes = placed.layout.boxes.map { placed.vehicle($0) }
            } else {
                let l = d.drivetrainLayout
                boxes = l.parts.filter { $0.component == part && $0.box != l.driver.box }.map(\.box)
            }
            guard let first = boxes.first else { return nil }
            let lo = boxes.reduce(first.min) { simd_min($0,$1.min) }, hi = boxes.reduce(first.max) { simd_max($0,$1.max) }
            let centre = (lo+hi)/2
            return CameraFocus(key:.part(part),centre:V3(Float(centre.x),Float(centre.y),Float(centre.z)),
                               radius:Float(simd_length(hi-lo)/2),inside:true)
        }
        if let mount, mount < d.mountCount {
            let t = d[mount:mount], height = Float(t.shell?.height ?? 0)
            return CameraFocus(key:.mount(mount),centre:V3(Float(t.ring.position),BenchVehicle.deckY(d)+height/2,Float(t.ring.lateral)),
                               radius:max(Float(t.ring.diameter/2)+0.3,height),inside:false)
        }
        return nil
    }
}

/// The orbiting camera, kept inside the hall. While a part is selected it orbits that part; deselecting brings it back to
/// the middle of the vehicle at the zoom and tilt it had before.
struct WorkshopCamera {
    static let fieldOfView: Float = .pi*50/180
    static let homeView = Camera(eye:V3(7.8,5.1,8.6),target:V3(0,1.05,0))
    static let distances: ClosedRange<Float> = 2.5...30
    var orbit = OrbitCamera(homeView)
    /// The selected part the orbit is centred on.
    var focus: CameraFocus.Key?
    /// The zoom and tilt before the first part was selected, given back on deselecting.
    private var overview: (distance: Float, pitch: Float)?
    /// A glide between centres. It adds its change each frame, so orbiting, panning and zooming still work during it.
    private struct Glide { let target: V3, distance: Float, pitch: Float, yaw: Float; var progress: Float = 0 }
    private var glide: Glide?
    static let glideTime: Float = 0.45
    /// Looking down at least this steeply (radians) over the hull sides at a part inside the hull.
    static let insidePitch: Float = 0.8

    mutating func apply(_ p: PointerInput) {
        orbit.orbit(yaw:-p.orbit.x*0.006,pitch:p.orbit.y*0.005)
        orbit.pan(right:-p.pan.x*0.0016,up:p.pan.y*0.0016)
        orbit.zoom(p.zoom)
        orbit.distance = min(max(orbit.distance,Self.distances.lowerBound),Self.distances.upperBound)
        let room = WorkshopHall.interior
        orbit.target = simd_clamp(orbit.target,V3(room.min.x+1,0.3,room.min.z+1),V3(room.max.x-1,6,room.max.z-1))
    }
    /// Starts a glide when the selection changes: onto a part, framing it and never zooming out to do so, or back to the
    /// vehicle's middle. A part inside the hull is seen from above the open roof: steeply enough to clear the hull sides, and
    /// from the middle of the hull when it sits towards one end, so the glacis or the rear plate is never in the way.
    mutating func follow(_ f: CameraFocus?) {
        guard f?.key != focus else { return }
        if focus == nil { overview = (orbit.distance,orbit.pitch) }
        focus = f?.key
        let target: V3, distance: Float
        var pitch = orbit.pitch, yaw = orbit.yaw
        if let f {
            target = f.centre
            distance = min(orbit.distance,min(max(f.radius*3.2,Self.distances.lowerBound),12))
            if f.inside {
                pitch = max(pitch,Self.insidePitch)
                if abs(f.centre.x) > Self.endReach {
                    // Three-quarters from the middle of the hull, on the side the camera is already on.
                    let side: Float = cos(orbit.yaw) >= 0 ? 1 : -1
                    yaw = atan2(f.centre.x > 0 ? -1 : 1,side*0.75)
                }
            }
        } else {
            target = Self.homeView.target; distance = overview?.distance ?? orbit.distance; pitch = overview?.pitch ?? orbit.pitch
            overview = nil
        }
        glide = Glide(target:target-orbit.target,distance:log(distance/orbit.distance),pitch:pitch-orbit.pitch,
                      yaw:remainder(yaw-orbit.yaw,2 * .pi))
    }
    /// A part further than this from the middle of the hull (metres) is looked at from the middle.
    static let endReach: Float = 0.4
    /// Moves the glide on by `elapsed` seconds, smoothly in and out.
    mutating func step(_ elapsed: Float) {
        guard var g = glide else { return }
        func ease(_ t: Float) -> Float { t*t*(3-2*t) }
        let before = ease(g.progress)
        g.progress = min(1,g.progress+elapsed/Self.glideTime)
        let part = ease(g.progress)-before
        orbit.target += g.target*part
        orbit.distance *= exp(g.distance*part)
        orbit.yaw += g.yaw*part
        orbit.pitch = min(max(orbit.pitch+g.pitch*part,OrbitCamera.pitchRange.lowerBound),OrbitCamera.pitchRange.upperBound)
        glide = g.progress < 1 ? g : nil
    }
    var isGliding: Bool { glide != nil }
    /// Back to the home view, still centred on nothing in particular even if a part stays selected.
    mutating func reset() {
        let kept = focus
        self = WorkshopCamera()
        focus = kept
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
    private struct FocusInputs: Equatable { let design: VehicleDesign, part: Component?, mount: Int? }
    private var focusInputs: FocusInputs?, focus: CameraFocus?
    /// The selected part to orbit. A selection made by pressing on a part takes effect once the button is up, so the view
    /// never moves under a drag.
    private func followSelection(_ elapsed: Double) {
        let inputs = FocusInputs(design:store.design,part:store.focusedPart,mount:store.focusedMount)
        if inputs != focusInputs { focusInputs = inputs; focus = CameraFocus.of(inputs.design,part:inputs.part,mount:inputs.mount) }
        if NSEvent.pressedMouseButtons & 1 == 0 { camera.follow(focus) }
        camera.step(Float(min(elapsed,0.1)))
    }
    private var lastCutaway=CutawayScope.closed
    private var lastDesign:VehicleDesign?
    init(renderer: WorkshopRenderer,store:WorkshopStore) { self.renderer = renderer; self.store=store }
    private func syncVehicle() throws {
        let d=store.design
        guard lastDesign != d || lastCutaway != store.cutawayScope else {return}
        let oldHull=lastDesign?.hull, oldForm=oldHull?.form ?? BodyForm(), form=d.hull.form ?? BodyForm()
        let mountsChanged=oldForm.grid != form.grid || oldForm.foot != form.foot || oldForm.innerBeltWidth != form.innerBeltWidth || oldForm.shoulderHeight != form.shoulderHeight ||
            oldForm.belt.front != form.belt.front || oldForm.belt.rear != form.belt.rear
        if lastDesign?.runningGear != d.runningGear || mountsChanged ||
            oldHull?.length != d.hull.length || oldHull?.height != d.hull.height || oldHull?.width != d.hull.width ||
            oldHull?.groundClearance != d.hull.groundClearance ||
            lastDesign?.powertrain.finalDrive.sprocketDiameter != d.powertrain.finalDrive.sprocketDiameter {
            try renderer.updateBench(.runningGear,mesh:BenchVehicle.gear(d))
        }
        if lastCutaway != store.cutawayScope || lastDesign?.hull != d.hull || lastDesign?.runningGear != d.runningGear ||
            lastDesign?.hasPrimaryMount != d.hasPrimaryMount || lastDesign?.turret != d.turret || lastDesign?.additionalTurrets != d.additionalTurrets {
            try renderer.updateBench(.body,mesh:BenchVehicle.body(d,scope:store.cutawayScope))
        }
        let hasEngine=d.powertrain.isFitted(.engine)
        if lastDesign == nil || lastDesign?.powertrain.engine != d.powertrain.engine || lastDesign?.hull != d.hull ||
            lastDesign?.runningGear.sprocket != d.runningGear.sprocket || lastDesign?.powertrain.isFitted(.engine) != hasEngine {
            try renderer.updateBench(.engine,mesh:hasEngine ? EngineMesh.mesh(d) : Mesh())
        }
        // The train follows the hull, the running gear and its own settings; the propeller shaft also follows the engine.
        let oldTrain=lastDesign?.powertrain, train=d.powertrain
        let trainChanged=lastDesign == nil || lastDesign?.hull != d.hull || lastDesign?.runningGear != d.runningGear ||
            oldTrain?.clutch != train.clutch || oldTrain?.gearbox != train.gearbox || oldTrain?.steering != train.steering ||
            oldTrain?.finalDrive != train.finalDrive || oldTrain?.shaftRouting?.setback != train.shaftRouting?.setback ||
            oldTrain?.fitted != train.fitted || oldTrain?.shafts != train.shafts ||
            ((train.shaftRouting?.setback ?? 0)>0 && oldTrain?.engine != train.engine)
        if trainChanged { try renderer.updateBench(.drivetrain,mesh:DrivetrainMesh.mesh(d)) }
        if trainChanged || oldTrain?.engine != train.engine || oldTrain?.shaftRouting != train.shaftRouting { try renderer.updateBench(.shaft,mesh:DrivetrainMesh.shaft(d)) }
        lastCutaway=store.cutawayScope
        lastDesign=d
    }
    func resetCamera() { camera.reset() }

    func draw(in view: MTKView) {
        guard let view = view as? InputView else { return }
        let now = CACurrentMediaTime(), elapsed = now-lastTime; lastTime = now
        frameInterval += (min(elapsed,0.25)-frameInterval)*0.1
        view.releaseKeysIfInactive()
        camera.apply(view.takePointer())
        followSelection(elapsed)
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
