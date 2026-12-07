import Cocoa
import MetalKit
import BTCore
import BTSim
import BTScene
import BTRender
import BTShell

/// Runs each displayed frame: reads input, advances the simulation in whole fixed steps,
/// poses the vehicle between the last two steps and hands the frame to the renderer.
final class RangeLoop: NSObject, MTKViewDelegate {
    let renderer: RangeRenderer
    private(set) var vehicle: ReferenceVehicle
    private(set) var stand = TestStand(limits: .init(gunElevation: ReferenceVehicle.gunElevation))
    private var clock = FixedStepClock(rate: TestStand.rate)
    var orbit = OrbitCamera(.range)
    var preset = Weather.snowfall
    var paused = false
    var showsOverlay = true { didSet { overlay?.isHidden = !showsOverlay } }
    weak var overlay: DebugOverlay?

    private var weather = Weather.snowfall.state
    private var weatherTime: Float = 0
    private var lastTime = CACurrentMediaTime()
    private let inflight = DispatchSemaphore(value: RangeRenderer.framesInFlight)
    // Smoothed timings for the overlay, in seconds.
    private var frameInterval = 1.0/60, encodeTime = 0.0, gpuTime = 0.0
    private var stepsLastFrame = 0, lastReadout = 0.0

    init(renderer: RangeRenderer, vehicle: ReferenceVehicle) {
        self.renderer = renderer; self.vehicle = vehicle
    }
    func resetCamera() { orbit = OrbitCamera(.range) }

    func draw(in view: MTKView) {
        guard let view = view as? InputView else { return }
        let now = CACurrentMediaTime(), elapsed = now-lastTime; lastTime = now
        frameInterval += (min(elapsed,0.25)-frameInterval)*0.1
        let dt = Float(min(0.1,elapsed))
        if !paused { weatherTime += dt; weather += (preset.state-weather)*(1-exp(-dt*1.55)) }

        view.releaseKeysIfInactive()
        let throttle = max(-1,min(1,view.axis(.w,.s)+view.axis(.up,.down)))
        let input = ControlInput(traverse: view.axis(.q,.e), elevate: view.axis(.r,.f), throttle: throttle)
        let pointer = view.takePointer()
        orbit.orbit(yaw: -pointer.orbit.x*0.006, pitch: pointer.orbit.y*0.005)
        orbit.pan(right: -pointer.pan.x*0.0016, up: pointer.pan.y*0.0016)
        orbit.zoom(pointer.zoom)

        stepsLastFrame = clock.advance(elapsed)
        for _ in 0..<stepsLastFrame { stand.step(input, dt: Float(clock.step)) }
        let state = stand.interpolated(clock.alpha)
        vehicle.apply(VehiclePose(turretYaw: state.turretYaw, gunPitch: state.gunPitch, trackTravel: state.trackTravel))

        guard view.drawableSize.width>0, view.drawableSize.height>0, inflight.wait(timeout: .now()) == .success else { return }
        guard let drawable = view.currentDrawable, let cmd = renderer.queue.makeCommandBuffer() else { inflight.signal(); return }
        let started = CACurrentMediaTime()
        do {
            let frame = FrameInput(time: weatherTime, weather: weather, camera: orbit.camera, batches: vehicle.drawBatches())
            try renderer.encode(to: drawable.texture, on: cmd, frame: frame)
        } catch { inflight.signal(); view.isPaused = true; NSApp.presentError(error); return }
        encodeTime += (CACurrentMediaTime()-started-encodeTime)*0.1
        cmd.addCompletedHandler { [weak self, inflight] buffer in
            inflight.signal()
            let gpu = buffer.gpuEndTime-buffer.gpuStartTime
            DispatchQueue.main.async {
                if let error = buffer.error { view.isPaused = true; NSApp.presentError(error) }
                else if let self { self.gpuTime += (gpu-self.gpuTime)*0.1 }
            }
        }
        cmd.present(drawable); cmd.commit()
        if showsOverlay, now-lastReadout>0.2 { lastReadout = now; overlay?.show(readout(state)) }
    }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    private func readout(_ s: TestStand.State) -> String {
        func ms(_ seconds: Double) -> String { String(format: "%5.2f", seconds*1000) }
        func degrees(_ radians: Float) -> String {
            var a = radians.truncatingRemainder(dividingBy: 2 * .pi)
            if a > .pi { a -= 2 * .pi } else if a < -.pi { a += 2 * .pi }
            return String(format: "%+6.1f°", a*180 / .pi)
        }
        let stats = renderer.stats
        return """
        frame \(ms(frameInterval)) ms  \(Int((1/frameInterval).rounded())) fps
        cpu   \(ms(encodeTime)) ms  gpu \(ms(gpuTime)) ms
        sim   \(Int(TestStand.rate)) Hz  \(stepsLastFrame) steps  tick \(s.ticks)
        draws \(stats.drawCalls)  instances \(stats.instances)  triangles \(stats.triangles.formatted())
        turret \(degrees(s.turretYaw))  gun \(degrees(s.gunPitch))
        tracks \(String(format: "%+5.1f", s.trackSpeed*3.6)) km/h  run \(String(format: "%.1f", s.trackTravel.x)) m
        camera \(String(format: "%5.1f", orbit.distance)) m  yaw \(degrees(orbit.yaw))  pitch \(degrees(orbit.pitch))

        Q/E traverse  R/F elevate  W/S run tracks
        drag orbit  right-drag pan  scroll zoom  C reset
        """
    }
}
