import Cocoa
import Metal
import simd
import BTCore
import BTDesign
import BTScene
import BTRender
import BTShell

private func require(_ condition: Bool,_ message: @autoclosure () -> String) throws {
    if !condition { throw RangeError.message(message()) }
}

/// Design model, parts catalogue, icons and hall geometry, without a window or GPU.
func checkWorkshop() throws -> String {
    let parameters = ParameterCatalog.all
    try require(Set(parameters.map(\.id)).count == parameters.count, "Two parameters share an id.")
    let blank = VehicleDesign()
    for p in parameters {
        let v = p.value(in:blank)
        try require(p.range.contains(v), "\(p.id) starts at \(v), outside \(p.range).")
        try require(abs(p.snapped(v)-v) < 1e-9, "\(p.id) starts off its \(p.step) step.")
        var d = blank
        p.set(p.range.upperBound+1e4,in:&d); try require(abs(p.value(in:d)-p.range.upperBound) < 1e-9, "\(p.id) does not clamp at the top.")
        p.set(p.range.lowerBound-1e4,in:&d); try require(abs(p.value(in:d)-p.range.lowerBound) < 1e-9, "\(p.id) does not clamp at the bottom.")
        try require(!p.text(v).isEmpty && !p.title.isEmpty && !p.help.isEmpty, "\(p.id) has no label, value text or help.")
        if p.kind == .number || p.kind == .count {
            let parsed = p.parse(p.text(v))
            try require(parsed.map { abs($0-v) <= p.step/2+1e-9 } == true, "\(p.id) cannot read back “\(p.text(v))”.")
        }
        if p.kind == .choice { try require(p.options.count >= 2, "\(p.id) offers no choice.") }
    }
    for c in Component.allCases {
        try require(!ParameterCatalog.groups(for:c).isEmpty, "\(c.title) has no parameters.")
        try require(!Readouts.of(c,blank).isEmpty, "\(c.title) has no readouts.")
        try require(Glyph.component(c) != nil, "\(c.title) has no icon.")
    }
    for a in DesignArea.allCases { try require(!a.components.isEmpty && Glyph.area(a) != nil, "\(a.title) has no components or icon.") }

    // Readouts stay finite at every extreme, and the warnings fire when they should.
    for corner in [false,true] {
        var d = blank
        for p in parameters { p.set(corner ? p.range.upperBound : p.range.lowerBound,in:&d) }
        for c in Component.allCases { for r in Readouts.of(c,d) {
            try require(!r.value.contains("nan") && !r.value.contains("inf"), "\(c.title) readout “\(r.title)” is \(r.value).")
        }}
    }
    var crowded = blank
    crowded.runningGear.roadWheels = 10; crowded.runningGear.wheelDiameter = 0.9; crowded.runningGear.contactLength = 4
    try require(Readouts.of(.runningGear,crowded).contains { $0.warning != nil }, "Overlapping road wheels were not flagged.")
    crowded.runningGear.suspension = .interleavedTorsionBar
    try require(!Readouts.of(.runningGear,crowded).contains { $0.title == "Wheel spacing" && $0.warning != nil }, "Interleaved wheels were flagged as overlapping.")
    var weak = blank; weak.powertrain.clutch.torqueCapacity = 400
    try require(Readouts.of(.clutch,weak).first?.warning != nil, "A slipping clutch was not flagged.")
    let speed = Readouts.topSpeed(blank)
    try require(speed > 30 && speed < 70, "The starting powertrain gives an implausible \(speed) km/h.")

    // Saved designs read back exactly; newer formats are refused; file names are safe.
    var edited = VehicleDesign(name:"AA variant / test: 2")
    for (i,p) in parameters.enumerated() { p.set(p.range.lowerBound+(p.range.upperBound-p.range.lowerBound)*Double(i%7)/6,in:&edited) }
    edited.description = "Self-propelled anti-aircraft variant.\nTwin “quoted” mounts, 1944."
    try require(try DesignArchive.decode(DesignArchive.encode(edited)) == edited, "A saved design did not read back identically.")
    let undescribed = try DesignArchive.encode(edited).removingDescription()
    try require(try DesignArchive.decode(undescribed).description == "", "A design saved before descriptions existed did not open.")
    let future = try DesignArchive.encode(edited).replacingFormat(with:DesignArchive.format+1)
    try require((try? DesignArchive.decode(future)) == nil, "A design from a newer format was accepted.")
    for (name,file) in [("AA variant / test: 2","AA variant - test- 2.json"),("","Untitled design.json"),("..hidden","hidden.json")] {
        try require(DesignArchive.fileName(for:name) == file, "“\(name)” saves as “\(DesignArchive.fileName(for:name))”, expected “\(file)”.")
    }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("workshop-check-\(UUID().uuidString)",isDirectory:true)
    defer { try? FileManager.default.removeItem(at:folder) }
    let library = DesignLibrary(directory:folder)
    try library.save(edited); try library.save(blank)
    try "not a design".write(to:folder.appendingPathComponent("notes.json"),atomically:true,encoding:.utf8)
    let entries = library.entries()
    try require(entries.count == 2 && Set(entries.map(\.name)) == [edited.name,blank.name], "The library listed \(entries.map(\.name)).")
    try require(try library.load(library.url(for:edited)) == edited, "A design loaded from the library changed.")

    try checkBenchEditing(in:folder)
    try checkTrackFit()

    // Parts catalogue and icons.
    for c in PartCategory.allCases {
        try require((c == .turrets || !PartCatalog.parts(in:c).isEmpty) && Glyph.category(c) != nil, "\(c.title) is empty or has no icon.")
    }
    try require(Set(PartCatalog.all.map(\.id)).count == PartCatalog.all.count, "Two parts share an id.")
    for part in PartCatalog.all { try require(Glyph.part(part.id) != nil, "\(part.name) has no icon.") }

    // The hall: finite geometry, the bay clear, lamps and camera bounds inside the walls.
    let scene = WorkshopScene()
    var triangles = 0
    for mesh in scene.library.meshes {
        triangles += mesh.triangleCount
        for v in mesh.vertices { try require(finite(v.position) && finite(v.normal), "The hall has a non-finite vertex.") }
    }
    let room = WorkshopHall.interior
    for l in scene.lamps { try require(all(l .> room.min) && all(l .< room.max), "A lamp hangs outside the hall.") }
    try require(room.max.x < WorkshopHall.length/2 && room.max.z < WorkshopHall.width/2 && room.max.y < WorkshopHall.eave, "The camera can leave the hall.")
    let bay = scene.library[scene.structure].vertices.filter { abs($0.position.x) < 4 && abs($0.position.z) < 4 && $0.position.y > 0.1 && $0.position.y < 4 }
    try require(bay.isEmpty, "Something stands in the empty build bay.")
    try require(simd_distance(WorkshopCamera().camera(lensShift:0).eye,WorkshopCamera.homeView.eye) < 1e-3, "The home view starts outside the hall.")

    return "\(parameters.count) parameters across \(Component.allCases.count) components, \(PartCatalog.all.count) parts with icons, track closure, tooth phase, wheel clearance, cutout picking, deck geometry, multi-turret library round trip, readouts, \(triangles.formatted()) hall triangles"
}

private func finite(_ v: V3) -> Bool { v.x.isFinite && v.y.isFinite && v.z.isFinite }
private extension Data {
    func replacingFormat(with format: Int) -> Data {
        let text = String(decoding:self,as:UTF8.self).replacingOccurrences(of:"\"format\" : \(DesignArchive.format)",with:"\"format\" : \(format)")
        return Data(text.utf8)
    }
    /// The same archive as an older build wrote it, with no description.
    func removingDescription() throws -> Data {
        var root = try JSONSerialization.jsonObject(with:self) as? [String: Any] ?? [:]
        var design = root["design"] as? [String: Any] ?? [:]
        design["description"] = nil
        root["design"] = design
        return try JSONSerialization.data(withJSONObject:root)
    }
}

/// Renders the hall from several viewpoints into `directory` and checks the frames are lit, stable and alive.
func verifyWorkshopFrames(_ directory: URL) throws -> String {
    guard let device = MTLCreateSystemDefaultDevice() else { throw RangeError.message("No Metal device is available for frame verification.") }
    try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
    let scene = WorkshopScene()
    let renderer = try WorkshopRenderer(device:device,meshes:scene.library.meshes,casters:scene.casters,emitters:scene.emitters,lamps:scene.lamps)
    try renderer.updateBench(.body,mesh:BenchVehicle.body(VehicleDesign()))
    try renderer.updateBench(.runningGear,mesh:BenchVehicle.gear(VehicleDesign()))
    func view(_ eye: V3,_ target: V3,shift: Float = 0) -> Camera {
        var c = Camera(eye:eye,target:target,fieldOfView:WorkshopCamera.fieldOfView); c.lensShift = SIMD2(shift,0); return c
    }
    func render(_ name: String?,_ camera: Camera,time: Float = 4,_ w: Int = 1280,_ h: Int = 800) throws -> [UInt8] {
        let pixels = try captureFrame(device:device,queue:renderer.queue,w,h) { try renderer.encode(to:$0,on:$1,frame:WorkshopFrameInput(time:time,camera:camera)) }
        let luma = stride(from:0,to:pixels.count,by:4).map { (Int(pixels[$0])*2+Int(pixels[$0+1])*5+Int(pixels[$0+2]))/8 }
        let sorted = luma.sorted(), low = sorted[sorted.count/50], high = sorted[sorted.count*49/50]
        try require(high-low > 60, "Low-contrast frame \(name ?? "") (\(low)…\(high)).")
        if let name { try savePNG(pixels,w,h,directory.appendingPathComponent(name+".png")) }
        return pixels
    }
    let home = WorkshopCamera().camera(lensShift:0)
    let hall = try render("Hall",home)
    try require(try render(nil,home) == hall, "A fixed-time frame was not repeatable.")
    let later = try render("Hall-later",home,time:9)
    try require(changedPixels(hall,later) > 40, "Dust did not move between frames.")
    _ = try render("Doorway",view(V3(6,2.2,-7),V3(22,2.4,1.5)))
    _ = try render("Bay",view(V3(-2,7.6,-11),V3(0,0,0)))
    _ = try render("Office-end",view(V3(14,3.2,7),V3(-14,2.6,-5)))
    _ = try render("Square",home,768,768)
    let panels = try render("Panels",view(home.eye,home.target,shift:(260-300)/1280.0))
    try require(changedPixels(hall,panels) > 1280*800/10, "The lens shift made no difference.")
    // GPU time per frame at a typical window size, after warm-up.
    let target = try makeRenderTarget(device,.bgra8Unorm,2880,1800,[.renderTarget])
    var times: [Double] = []
    for k in 0..<24 {
        guard let cmd = renderer.queue.makeCommandBuffer() else { break }
        try renderer.encode(to:target,on:cmd,frame:WorkshopFrameInput(time:Float(k)/60,camera:home))
        cmd.commit(); cmd.waitUntilCompleted()
        if k >= 4 { times.append(cmd.gpuEndTime-cmd.gpuStartTime) }
    }
    let median = times.sorted()[times.count/2]*1000
    let s = renderer.stats
    return "Metal passes: sun depth, hall, dust, air and finish; \(s.drawCalls) draws, \(s.triangles.formatted()) triangles; GPU \(String(format:"%.1f",median)) ms a frame at 2880 × 1800; 7 frames in \(directory.path)"
}

private func checkBenchEditing(in directory:URL) throws {
    var d=VehicleDesign()
    try require(d.mountCount==1 && d.turret.shell==nil && d.runningGear.suspension == .torsionBar,"Invalid starter vehicle.")
    d.moveMount(0,to:SIMD2(0.04,-0.05),snap:0.09)
    try require(d.turret.ring.center == .zero,"Hull centre snap failed.")
    d.moveMount(0,to:SIMD2(0.62,-0.04),snap:0.09)
    try require(d.turret.ring.center == SIMD2(0.62,0),"Longitudinal snap failed.")
    d.moveMount(0,to:SIMD2(30,30))
    let deck=RoofDeck(d.hull)
    try require(abs(deck.maxDiameter(at:d.turret.ring.center)-d.turret.ring.diameter)<1e-6,"Ring passed the roof border.")
    d.resizeMount(0,to:10)
    try require(d.containMounts(),"Resizing at an edge left the deck.")
    d=VehicleDesign()
    try require(d.addCutout(),"A second ring should fit on the default deck.")
    let other=d[mount:1].ring.center
    d.moveMount(1,to:-other)
    try require(d.containMounts(),"A ring dragged through another opening.")
    let mesh=BenchVehicle.body(d), top=BenchVehicle.deckY(d)
    try require(mesh.vertices.allSatisfy {finite($0.position) && finite($0.normal)}, "Invalid hull geometry.")
    func inRoofTriangle(_ p:SIMD2<Float>,_ a:V3,_ b:V3,_ c:V3)->Bool {
        func edge(_ a:V3,_ b:V3)->Float {(b.x-a.x)*(p.y-a.z)-(b.z-a.z)*(p.x-a.x)}
        let v=[edge(a,b),edge(b,c),edge(c,a)]
        return v.allSatisfy{$0>=0} || v.allSatisfy{$0<=0}
    }
    for i in stride(from:0,to:mesh.vertices.count,by:3) {
        let a=mesh.vertices[i].position,b=mesh.vertices[i+1].position,c=mesh.vertices[i+2].position
        guard a.y==top && b.y==top && c.y==top else {continue}
        for j in 0..<d.mountCount {
            let ring=d[mount:j].ring
            try require(!inRoofTriangle(SIMD2(Float(ring.position),Float(ring.lateral)),a,b,c),"Roof triangle covers a cutout.")
        }
    }
    let projection=DeckProjection(camera:WorkshopCamera().camera(lensShift:0.13),size:CGSize(width:1200,height:800),flipped:false)
    let point=V3(0.43,top,-0.30)
    guard let s=projection.screen(point),let hit=projection.onPlane(s,height:top) else {throw RangeError.message("Failed to pick the deck.")}
    try require(hypot(hit.x-Double(point.x),hit.y-Double(point.z))<0.001,"Lens-shifted deck picking drifted.")

    let store=WorkshopStore(library:DesignLibrary(directory:directory.appendingPathComponent("Vehicles")))
    store.design=d;store.selectMount(1);store.fit()
    try require(store.component == .turretRing && store.design.turret.shell==nil && store.currentMount.shell != nil,"Fitted the wrong cutout.")
    store.design[mount:1].shell?.height=0.91
    store.saveTurret(named:"Workshop check")
    guard let entry=store.turretLibrary.entries().first else {throw RangeError.message("Turret library did not persist.")}
    let target=store.design.turret.ring
    store.selectMount(0);store.fit(entry.assembly)
    try require(store.currentMount.shell?.height==0.91 && store.currentMount.ring.center==target.center && store.currentMount.ring.diameter==target.diameter,"Saved turret did not adapt to the destination ring.")
    try require(try DesignArchive.decode(DesignArchive.encode(store.design))==store.design,"Multi-turret design did not round-trip.")
    var legacy=try JSONSerialization.jsonObject(with:DesignArchive.encode(VehicleDesign())) as! [String:Any]
    var doc=legacy["design"] as! [String:Any], turret=doc["turret"] as! [String:Any],ring=turret["ring"] as! [String:Any]
    ring.removeValue(forKey:"lateral");turret["ring"]=ring;doc["turret"]=turret;doc.removeValue(forKey:"additionalTurrets")
    legacy["format"]=1;legacy["design"]=doc
    let migrated=try DesignArchive.decode(JSONSerialization.data(withJSONObject:legacy))
    try require(migrated.mountCount==1 && migrated.turret.ring.lateral==0 && migrated.turret.shell==nil,"Legacy ring migration failed.")
}

private func checkTrackFit() throws {
    let standard=VehicleDesign()
    let stock=TrackLayout(standard)
    try require(abs(stock.roadRadius*2-Float(standard.runningGear.wheelDiameter))<0.00001,
                "The default running gear should fit at its requested size.")
    for largeHull in [false,true] {
        for largeWheel in [false,true] {
            for finePitch in [false,true] {
                for interleaved in [false,true] {
                    var d=standard
                    d.hull.length=largeHull ? 10:3; d.hull.height=largeHull ? 2.2:0.8
                    d.hull.groundClearance=largeHull ? 0.7:0.2
                    d.runningGear.roadWheels=interleaved ? 12:6
                    d.runningGear.suspension=interleaved ? .interleavedTorsionBar:.torsionBar
                    d.runningGear.contactLength=largeHull ? 2:7.5
                    d.runningGear.wheelDiameter=largeWheel ? 1.6:0.25
                    d.powertrain.finalDrive.sprocketDiameter=largeWheel ? 1:0.35
                    d.runningGear.linkPitch=finePitch ? 0.08:0.25
                    d.runningGear.returnRollers=finePitch ? 6:0
                    d.runningGear.trackWidth=0.9; d.runningGear.trackOffset=0.7
                    let f=TrackLayout(d), spacing=f.run/Float(f.wheelCount-1)
                    try require(f.roadRadius>0 && f.run>0 && f.rollerRadius>0,"Degenerate wheel layout.")
                    try require((interleaved ? 2*spacing:spacing)>2*f.roadRadius,"Wheel discs overlap in one lateral lane.")
                    try require(f.offset-f.width*0.507>Float(d.lowerHullHalfWidth),"Connector entered the hull side.")
                    try require(f.top+f.outerDepth<Float(d.hull.groundClearance+d.hull.height*0.54),"Upper shoes entered a sponson.")
                    try require(abs(f.path.length-Float(f.links)*f.pitch)<0.0001,"The last shoe did not close at the first pin.")
                    try require(f.top-f.innerDepth-2*f.rollerRadius>f.roadY+f.roadRadius,"A return roller intersected a road wheel.")
                    let drive=SIMD2(f.driveX,f.endY)
                    // Walk back from pin zero around the upper drive quadrant. Pins must land in
                    // consecutive crown valleys and leave the crest in the open engagement pocket.
                    let step=2 * Float.pi/Float(f.teeth)
                    for j in 0...max(1,f.teeth/4) {
                        let a=Float.pi/2-Float(j)*step
                        let valley=drive+SIMD2(cos(a),sin(a))*f.pitchRadius
                        try require(simd_distance(f.path.point(at:-Float(j)*f.pitch),valley)<0.0002,"Sprocket and shoe phasing diverged.")
                    }
                }
            }
        }
    }
    var rear=standard; rear.runningGear.sprocket = .rear
    let front=BenchVehicle.gear(standard), back=BenchVehicle.gear(rear)
    try require(front.vertices.count==back.vertices.count,"Rear drive lost geometry.")
    let planes=(0..<stock.links).map { i -> SIMD3<Float> in
        let a=stock.path.point(at:Float(i)*stock.pitch), b=stock.path.point(at:Float(i+1)*stock.pitch)
        let t=simd_normalize(b-a), n=SIMD2(t.y,-t.x)
        return SIMD3(n.x,n.y,simd_dot(a,n)-stock.innerDepth)
    }
    var tyreSamples=0
    for i in stride(from:0,to:front.vertices.count,by:3) {
        let a=front.vertices[i], b=back.vertices[i+2]
        try require(finite(a.position) && finite(a.normal) && a.position.y>=0.048,"Track geometry crossed the turntable.")
        try require(simd_distance(a.position*V3(-1,1,1),b.position)<0.0001,"Rear drive did not mirror the assembly.")
        let lane=abs(a.position.z-stock.offset)/stock.width
        if Int(a.pigment.w)==Surface.rubber.rawValue && abs(lane-0.31)<0.00001 {
            let xy=SIMD2(a.position.x,a.position.y-WorkshopTracks.ground)
            try require(planes.allSatisfy{xy.x*$0.x+xy.y*$0.y <= $0.z+0.00002},"A tyre entered the inner shoe face.")
            tyreSamples+=1
        }
    }
    try require(tyreSamples>100,"No tyre contact samples were checked.")
}
