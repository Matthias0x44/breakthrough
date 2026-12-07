import Cocoa
import Metal
import simd
import BTCore
import BTSim
import BTScene
import BTRender
import BTShell

private func require(_ condition: Bool,_ message: @autoclosure () -> String) throws {
    if !condition { throw RangeError.message(message()) }
}

func checkScene(_ range: TestRange) throws {
    try require(MemoryLayout<Vertex>.stride==64 && MemoryLayout<Instance>.stride==80 && MemoryLayout<Frame>.stride==256,
                "Swift and Metal buffer layouts disagree.")
    try MaterialMaps.validateResources()
    for (id,mesh) in range.library.meshes.enumerated() {
        try require(!mesh.vertices.isEmpty && mesh.vertices.count%3==0, "Mesh \(id) is empty or not a triangle list.")
        for v in mesh.vertices {
            try require(v.position.x.isFinite && v.position.y.isFinite && v.position.z.isFinite &&
                        abs(simd_length_squared(v.normal)-1)<0.002, "Invalid vertex in mesh \(id).")
        }
    }
    try require(range.library[range.ground].vertices.count>50000, "The proving ground is missing geometry.")
    for (w,h) in [(1280,800),(800,800),(560,900)] {
        let vp = Camera.range.viewProjection(aspect: Float(w)/Float(h))
        for point in [V3(-3.2,0,1.5),V3(5.8,2.6,0),V3(-1,5.17,-0.46),range.lamp] {
            let p = vp*V4(point,1)
            try require(p.w>0 && abs(p.x/p.w)<1 && abs(p.y/p.w)<1 && p.z/p.w>0 && p.z/p.w<1, "Camera clipped a scene landmark at \(w) × \(h).")
        }
    }
    try checkArticulation(range.vehicle)
    try checkSimulation()
}

func checkArticulation(_ rest: ReferenceVehicle) throws {
    let path = rest.trackPath
    try require(abs(path.length-(4*2.47+2 * .pi*0.60))<1e-3, "Track path length is wrong: \(path.length) m.")
    try require(simd_distance(path.point(at:0),path.point(at:path.length))<1e-4 &&
                simd_distance(path.point(at:-0.5),path.point(at:path.length-0.5))<1e-4, "Track path does not close.")
    try require(rest.shoesPerTrack>=40 && abs(Float(rest.shoesPerTrack)*rest.shoePitch-path.length)<1e-3, "Shoes do not fill the track.")

    var turned = rest
    turned.apply(VehiclePose(turretYaw: .pi/2))
    let arm = ReferenceVehicle.gunPivot-ReferenceVehicle.turretPivot
    let expected = ReferenceVehicle.turretPivot+V3(arm.z,arm.y,-arm.x)
    guard let gun = turned.worldTransform(of:"gun") else { throw RangeError.message("The rig has no gun node.") }
    try require(simd_distance(gun.origin,expected)<1e-4, "Turret traverse does not carry the gun round its pivot.")

    // One pitch of travel moves every shoe into the place of the one behind it.
    var rolled = rest
    rolled.apply(VehiclePose(trackTravel: SIMD2(repeating: Double(rest.shoePitch))))
    for side in ["L","R"] {
        guard let moved = rolled.worldTransform(of:"shoe \(side)2"), let before = rest.worldTransform(of:"shoe \(side)1") else {
            throw RangeError.message("The rig has no track shoes.")
        }
        try require(simd_distance(moved.origin,before.origin)<1e-3, "Track shoes do not advance along the belt.")
    }
}

func checkSimulation() throws {
    var clock = FixedStepClock(rate: TestStand.rate)
    try require(clock.advance(0.021)==2 && abs(clock.alpha-0.52)<0.01, "Fixed-step clock miscounted a frame.")
    try require(clock.advance(5)==clock.maxStepsPerFrame && clock.alpha<=1, "Fixed-step clock did not cap a stalled frame.")

    let limits = TestStand.Limits(gunElevation: ReferenceVehicle.gunElevation), dt = Float(1/TestStand.rate)
    func script(_ i: Int) -> ControlInput {
        ControlInput(traverse: sin(Float(i)*0.013), elevate: (i/200)%2==0 ? 1 : -1, throttle: i<600 ? 1 : -0.5)
    }
    var a = TestStand(limits: limits), b = TestStand(limits: limits)
    for i in 0..<1200 {
        a.step(script(i),dt:dt); b.step(script(i),dt:dt)
        try require(abs(a.state.turretRate)<=limits.traverseRate*1.0001, "Turret exceeded its traverse rate.")
        try require(limits.gunElevation.contains(a.state.gunPitch), "Gun left its elevation range.")
    }
    try require(a.state==b.state, "Simulation is not deterministic.")

    var stand = TestStand(limits: limits)
    for _ in 0..<1200 { stand.step(ControlInput(elevate: 1, throttle: 1),dt:dt) }
    try require(stand.state.gunPitch==limits.gunElevation.upperBound && stand.state.trackSpeed==limits.forwardSpeed,
                "Gun or tracks did not reach their limits.")
    for _ in 0..<600 { stand.step(ControlInput(),dt:dt) }
    try require(stand.state.trackSpeed==0 && stand.state.gunRate==0, "Tracks or gun did not come to rest.")
    let mid = stand.interpolated(0.5)
    try require(mid.trackTravel==stand.state.trackTravel, "A vehicle at rest moved between steps.")
}

// Identical pipeline to the windowed renderer, with a readable final target.
func capture(_ renderer: RangeRenderer,_ w: Int,_ h: Int,_ frame: FrameInput) throws -> [UInt8] {
    try captureFrame(device:renderer.device,queue:renderer.queue,w,h) { try renderer.encode(to:$0,on:$1,frame:frame) }
}
private func changedPixels(_ a: [UInt8],_ b: [UInt8]) -> Int {
    stride(from:0,to:a.count,by:4).reduce(0) { $0 + (abs(Int(a[$1])-Int(b[$1]))>4 ? 1 : 0) }
}
func verifyGPU(_ renderer: RangeRenderer,_ vehicle: ReferenceVehicle,_ directory: URL) throws {
    try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
    let w = 1280, h = 800, rest = vehicle.drawBatches()
    func frame(_ preset: Weather,_ time: Float,_ batches: [DrawBatch],_ camera: Camera = .range) -> FrameInput {
        FrameInput(time:time,weather:preset.state,camera:camera,batches:batches)
    }
    var baseline = [UInt8]()
    for (name,preset,time) in [("Snowfall",Weather.snowfall,Float(7)),("Snowfall-later",.snowfall,Float(9)),("Sleet",.sleet,Float(7)),("Clearing",.clearing,Float(7))] {
        let pixels = try capture(renderer,w,h,frame(preset,time,rest))
        let red = stride(from:0,to:pixels.count,by:4).map{pixels[$0]}
        try require(Int(red.max()!)-Int(red.min()!)>65, "Low-contrast or empty frame: \(name)")
        if baseline.isEmpty { baseline = pixels }
        else { try require(changedPixels(baseline,pixels)>w*h/2000, "Insufficient visible change: \(name)") }
        try savePNG(pixels,w,h,directory.appendingPathComponent(name+".png"))
    }
    try require(try capture(renderer,w,h,frame(.snowfall,7,rest))==baseline, "Fixed-time render was not repeatable.")
    let square = try capture(renderer,768,768,frame(.snowfall,7,rest))
    try savePNG(square,768,768,directory.appendingPathComponent("Square.png"))

    // Moving the turret, gun and tracks must show, shadows included.
    var posed = vehicle
    posed.apply(VehiclePose(turretYaw: 0.6, gunPitch: 0.2, trackTravel: SIMD2(1.37,1.37)))
    let articulated = try capture(renderer,w,h,frame(.snowfall,7,posed.drawBatches()))
    try require(changedPixels(baseline,articulated)>w*h/200, "Articulation made no visible change.")
    try savePNG(articulated,w,h,directory.appendingPathComponent("Articulated.png"))
    // The far side and the front, where mirrored wheels and the moving shadow are easiest to judge.
    var orbit = OrbitCamera(.range); orbit.orbit(yaw: 2.3, pitch: 0.32); orbit.distance = 13
    let far = try capture(renderer,w,h,frame(.clearing,7,posed.drawBatches(),orbit.camera))
    try savePNG(far,w,h,directory.appendingPathComponent("Orbit.png"))
    print("PASS • Metal passes, weather, deterministic replay, resize, articulation and orbit view on \(renderer.device.name)")
}
