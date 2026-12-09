import Foundation
import simd
import BTCore
import BTDesign

private func require(_ condition: Bool,_ message: @autoclosure () -> String) throws {
    if !condition { throw RangeError.message(message()) }
}

/// Clutch, gearbox, steering, final drives and the driver's place: gears that mesh, a stock train that fits without a
/// warning at either end of the hull, choices that cost something, parts and controls inside the hull, and meshes that
/// stay where their layout puts them.
func checkDrivetrain() throws -> String {
    let blank = VehicleDesign.complete

    // Gear sets: forward pairs share the original's 60-tooth centre distance, reverse leaves room for its idler,
    // no pinion is under 12 teeth and the ratios fall from first to top.
    var sets = 0
    for forward in 2...8 { for reverse in 0...1 { for first in [1.5,2.4,3.6,4.0] { for top in [0.6,0.78,1.0,1.5] {
        var g = Gearbox(); g.forwardGears = forward; g.reverseGears = reverse; g.firstRatio = first; g.topRatio = top
        let set = GearSet(g)
        try require(set.forward.count == forward && (set.reverse != nil) == (reverse == 1), "Wrong gear count for \(forward)+\(reverse).")
        for s in set.forward {
            try require(s.input+s.output == GearSet.toothSum, "Gear \(s.label) is \(s.input):\(s.output), off the centre distance.")
        }
        for s in set.all { try require(min(s.input,s.output) >= GearSet.smallestPinion, "Gear \(s.label) has a \(min(s.input,s.output))-tooth pinion.") }
        if let r = set.reverse { try require(r.input+r.output <= 54, "Reverse \(r.input):\(r.output) leaves no room for the idler.") }
        try require(zip(set.forward,set.forward.dropFirst()).allSatisfy { $0.ratio >= $1.ratio }, "Ratios rise in \(set.forward.map(\.label)).")
        sets += 1
    }}}}

    // The stock train fits without a warning with the sprockets at either end, once the engine has been kept clear of it.
    var rear = blank; rear.runningGear.sprocket = .rear; rear.containEngine()
    for (name,d) in [("front",blank),("rear",rear)] {
        for c in [Component.gearbox,.steering,.finalDrive] {
            let warnings = Readouts.of(c,d).compactMap(\.warning)
            try require(warnings.isEmpty, "The stock \(c.title.lowercased()) warns with \(name) sprockets: \(warnings).")
            let ids = Readouts.of(c,d).map(\.id)
            try require(Set(ids).count == ids.count, "The \(c.title.lowercased()) lists a readout twice.")
        }
        let fit = d.drivetrainFit()
        try require(fit.fouledTurrets.isEmpty && (fit.shaftUnderBasket ?? 1) >= 0, "The stock train fouls the basket with \(name) sprockets.")
        let l = d.drivetrainLayout
        try require(l.steeringShortfall == 0 && l.steeringFloorClearance >= 0 && l.shaftAngle <= 12,
                    "The stock train is cramped with \(name) sprockets (\(l.steeringShortfall) m short, \(l.shaftAngle)° shaft).")
    }

    // Every choice gains something and pays for it.
    func perf(_ change: (inout VehicleDesign) -> Void) -> (DrivetrainPerformance,DrivetrainLayout,VehicleDesign) {
        var d = blank; change(&d); return (DrivetrainPerformance(d),d.drivetrainLayout,d)
    }
    let (stock,stockLayout,_) = perf { _ in }
    let (plates,platesLayout,_) = perf { $0.powertrain.clutch.plates = 5 }
    try require(plates.clutchMargin > stock.clutchMargin && plates.masses.clutch > stock.masses.clutch && platesLayout.bellLength > stockLayout.bellLength,
                "More clutch plates should hold more torque in a longer, heavier bell.")
    let (springs,_,_) = perf { $0.powertrain.clutch.springLoad = 20 }
    let springPedal = { var c = Clutch(); c.springLoad = 20; return c.pedalForce }()
    try require(springs.clutchMargin > stock.clutchMargin && springPedal > Clutch().pedalForce, "Stiffer springs should hold more and weigh on the pedal.")
    let (coupling,_,_) = perf { $0.powertrain.clutch.type = .fluidCoupling }
    try require(coupling.efficiency < stock.efficiency, "A fluid coupling should cost efficiency.")
    let (converter,_,_) = perf { $0.powertrain.clutch.type = .torqueConverter }
    try require(converter.tractiveEffort > stock.tractiveEffort && converter.efficiency < coupling.efficiency,
                "A torque converter should multiply torque at stall and lose more power.")
    let (eight,eightLayout,_) = perf { $0.powertrain.gearbox.forwardGears = 8 }
    try require(eight.shiftDrop.power > stock.shiftDrop.power && eight.masses.gearbox > stock.masses.gearbox && eightLayout.caseRear < stockLayout.caseRear,
                "More gears should close the steps in a longer, heavier case.")
    let (coarse,coarseLayout,_) = perf { $0.powertrain.gearbox.module = 0.009 }
    try require(coarse.gearMargin > stock.gearMargin && coarse.masses.gearbox > stock.masses.gearbox && coarseLayout.cross.y > stockLayout.cross.y,
                "Coarser teeth should be stronger, heavier and stand the cross shaft higher.")
    let (synchro,_,_) = perf { $0.powertrain.gearbox.type = .synchromesh }
    try require(synchro.gearMargin < stock.gearMargin, "Synchroniser cones should take strength from the gears.")
    try require({ var g = Gearbox(); g.type = .synchromesh; return g.shiftTime }() < Gearbox().shiftTime, "Synchromesh should shift faster.")
    let (lowGear,_,_) = perf { $0.powertrain.finalDrive.ratio = 11 }
    try require(lowGear.tractiveEffort > stock.tractiveEffort && lowGear.speeds.last! < stock.speeds.last!, "A lower final drive should pull harder and run slower.")
    let (bigDrum,bigLayout,bigDesign) = perf { $0.powertrain.steering.type = .clutchAndBrake; $0.powertrain.steering.brakeDrum = 0.6 }
    let (smallDrum,_,_) = perf { $0.powertrain.steering.type = .clutchAndBrake; $0.powertrain.steering.brakeDrum = 0.3 }
    try require(bigDrum.steeringEffort < smallDrum.steeringEffort, "A bigger brake drum should ease the levers.")
    try require(bigLayout.steeringFloorClearance < 0 && Readouts.of(.steering,bigDesign).contains { $0.warning != nil },
                "Drums too big for the cross shaft's height went unflagged.")
    for type in SteeringType.allCases {
        var s = Steering(); s.type = type
        try require(s.turnLoss <= Steering().turnLoss || type == .clutchAndBrake, "\(type) should waste less power in a turn than a controlled differential.")
        try require(s.canNeutralSteer == [.doubleDifferential,.tripleDifferential,.hydrostatic].contains(type), "\(type) pivot turning is wrong.")
    }

    // Layout: the final drive's output is the sprocket's axle, it passes the hull side to the hub, and the tracks' height agrees with the mesh.
    try require(Float(HullInterior.trackLift) == WorkshopTracks.ground, "The layout and the track mesh disagree on the track height.")
    var meshes = 0, triangles = 0
    for sprocket in SprocketPosition.allCases {
        for clutch in ClutchType.allCases { for steering in SteeringType.allCases { for final in FinalDriveType.allCases {
            var d = blank; d.runningGear.sprocket = sprocket
            d.powertrain.clutch.type = clutch; d.powertrain.steering.type = steering; d.powertrain.finalDrive.type = final
            d.containEngine()
            let l = d.drivetrainLayout, interior = HullInterior(d)
            try require(simd_distance(l.finalOutput,SIMD2(l.sprocket.x,l.sprocket.y)) < 1e-9, "The final drive's output is off the sprocket's axle.")
            try require(l.finalInner < l.finalOuter && l.finalOuter < l.hullInside && l.hullInside < l.hullSkin && l.hullSkin < l.hubInner,
                        "The final drive, hull side and sprocket hub are out of order across the hull.")
            try require(simd_distance(l.finalInput,SIMD2(l.cross.x,l.cross.y)) < 1e-9, "The final drive's input is off the cross shaft.")

            // The engine's range keeps it clear of the clutch and gearbox, and its propeller shaft's joints stay workable.
            if let range = d.engineRange() {
                for x in [range.x.lowerBound,range.x.upperBound] {
                    var e = d; e.powertrain.engine.position = x
                    let placed = e.enginePlacement, train = e.drivetrainLayout
                    let engine = EngineBox(points:placed.layout.boxes.map { placed.vehicle($0) }.flatMap { [$0.min,$0.max] })
                    for part in train.parts where part.component == .gearbox {
                        try require(engine.max.x <= part.box.min.x || engine.min.x >= part.box.max.x, "The engine's range lets it into the \(part.component).")
                    }
                    try require(train.shaftAngle <= 12.5, "The propeller shaft bends \(Int(train.shaftAngle))° with the engine at \(x).")
                }
            }

            // The driver's controls sit inside the hull.
            let dr = l.driver
            var points = [dr.seat.position,dr.leftGrip.position,dr.rightGrip.position,dr.brakePedal.position,dr.throttlePedal.position,dr.gearKnob.position,dr.eye]
            if let c = dr.clutchPedal { points.append(c.position) }
            try require((dr.clutchPedal != nil) == d.powertrain.clutch.isFriction, "Only a friction clutch has a pedal.")
            try require((dr.controls == .wheel) == d.powertrain.steering.usesWheel, "\(steering) has the wrong controls.")
            for p in points {
                let b = interior.bounds(at:p.y)
                try require(p.y >= interior.floorHeight && p.y <= interior.ceiling && p.x >= b.rear && p.x <= b.front && abs(p.z) <= b.half,
                            "A driver's control at \(p) is outside the hull with \(sprocket) sprockets.")
            }

            // The mesh is finite and stays inside the hull, out to the sprocket hubs.
            let mesh = DrivetrainMesh.mesh(d), shaft = DrivetrainMesh.shaft(d)
            try require(mesh.vertices.count > 3000 && !shaft.vertices.isEmpty, "The \(clutch)/\(steering)/\(final) train has no mesh.")
            let half = d.hull.length/2+0.3
            for v in mesh.vertices+shaft.vertices {
                try require(finite(v.position) && finite(v.normal), "The drivetrain mesh has a bad vertex.")
                let p = SIMD3<Double>(v.position)
                try require(abs(p.x) <= half && p.y >= interior.floorHeight-0.01 && p.y <= interior.ceiling && abs(p.z) <= l.hubInner+0.005,
                            "The \(clutch)/\(steering)/\(final) train reaches \(p), outside the hull.")
            }
            let ends = [l.engineOutput,l.gearboxInput]
            for e in ends { try require(shaft.vertices.contains { simd_distance(SIMD3<Double>($0.position),e) < 0.09 }, "The propeller shaft misses its flange at \(e).") }
            meshes += 1; triangles += mesh.vertices.count/3
        }}}
    }

    // Saves from before the train was modelled keep their choices and take the stock values for the rest.
    let data = try DesignArchive.encode(blank)
    guard var root = try JSONSerialization.jsonObject(with:data) as? [String:Any], var design = root["design"] as? [String:Any],
          var power = design["powertrain"] as? [String:Any] else { throw RangeError.message("The archive's layout changed.") }
    power["clutch"] = ["type":"fluidCoupling","torqueCapacity":3000] as [String:Any]
    power["gearbox"] = ["type":"synchromesh","forwardGears":6] as [String:Any]
    power["steering"] = ["type":"doubleDifferential","fixedRadius":12] as [String:Any]
    power["finalDrive"] = ["type":"chain","ratio":5] as [String:Any]
    design["powertrain"] = power; root["design"] = design; root["format"] = 4
    let old = try DesignArchive.decode(JSONSerialization.data(withJSONObject:root)).powertrain
    try require(old.clutch.type == .fluidCoupling && old.clutch.plates == Clutch().plates && old.gearbox.type == .synchromesh &&
                old.gearbox.forwardGears == 6 && old.gearbox.module == Gearbox().module && old.steering.type == .doubleDifferential &&
                old.steering.brakeDrum == Steering().brakeDrum && old.finalDrive.type == .chain && old.finalDrive.ratio == 5,
                "An older save lost or garbled its drivetrain.")

    try checkShaftRouting()
    try checkFitting()
    try checkCameraFocus()
    return "camera focus on selected parts, an empty starting hull, parts fitted and shafts run by hand, the shaft on the engine's flange, editable shaft meshes, projected joint drags, undo and route persistence, \(sets) gear sets, stock train at both ends, drivetrain trade-offs, \(meshes) drivetrain meshes (\(triangles.formatted()) triangles) inside the hull"
}

private func finite(_ v: V3) -> Bool { v.x.isFinite && v.y.isFinite && v.z.isFinite }

private func checkShaftRouting() throws {
    let store=WorkshopStore(),undo=UndoManager()
    undo.groupsByEvent=false
    store.design = .complete
    store.select(Component.gearbox);store.editShaftRoutes()
    try require(store.routeLink == .propeller && store.cutaway,"Gearbox did not open the propeller shaft editor.")
    let stock=store.design, stockLayout=stock.drivetrainLayout
    try require(stock.shaftInterference(.propeller,layout:stockLayout)==nil,"Stock propeller shaft obstructed.")
    let projection=DeckProjection(camera:WorkshopCamera().camera(lensShift:0.09),size:CGSize(width:1200,height:800),flipped:false)
    let tool=ShaftRouteTool()
    store.addShaftJoint()
    let before=store.design
    let straight=before.drivetrainLayout.shaft(.propeller), origin=straight.points[1]
    let target=origin+SIMD3(0.14,0,0.18)
    guard let p=projection.screen(V3(origin)),let q=projection.screen(V3(target)) else {throw RangeError.message("Shaft handle outside test camera.")}
    tool.begin(p,store:store,projection:projection);tool.move(q,store:store,projection:projection)
    undo.beginUndoGrouping();tool.end(store,undo:undo);undo.endUndoGrouping()
    let bent=store.design, run=bent.drivetrainLayout.shaft(.propeller)
    try require(simd_distance(run.points[1],target)<0.001 && run.start==straight.start && run.end==straight.end && run.length>straight.length && run.jointAngle>straight.jointAngle,"Dragging a joint failed to reshape the shaft between its flanges.")
    undo.undo();try require(store.design==before,"Route drag undo did not restore the straight joint.")
    undo.redo();try require(store.design==bent,"Route drag redo lost the bend.")
    let drawn=DrivetrainMesh.shaft(bent), old=DrivetrainMesh.shaft(before)
    try require(drawn.vertices.count==old.vertices.count && zip(drawn.vertices,old.vertices).contains{simd_distance($0.position,$1.position)>0.1},"Route drag moved the overlay but did not move the mesh.")
    _=store.moveEngine(to:SIMD2(-1.85,0.04),snap:0)
    let moved=store.design.drivetrainLayout.shaft(.propeller)
    try require(moved.start != run.start && moved.end==run.end && moved.points[1] != run.points[1],"Saved joint did not follow its engine.")
    store.routeGuide=0;store.moveShaftJoint(0,to:SIMD3(150,100,100))
    let bounded=store.design.drivetrainLayout.shaft(.propeller)
    let space=HullInterior(store.design), joint=bounded.points[1]
    try require(joint.y<=space.ceiling && bounded.guides[0].station<1 && abs(joint.z)<=space.bounds(at:joint.y).half,"Dragged joint escaped the hull.")
    store.removeShaftJoint(all:true)
    for rear in [false,true] {
        var vehicle=stock
        if rear {vehicle.runningGear.sprocket = .rear;vehicle.containEngine();_=vehicle.moveEngine(to:SIMD2(0.42,0))}
        store.design=vehicle
        let fixed=vehicle.drivetrainLayout
        store.routeLink = .left;store.addShaftJoint()
        try require(store.design==vehicle && !fixed.shaft(.left).enabled,"A short direct coupling accepted a joint.")
        store.changeSetback(0.70)
        let remote=store.design.drivetrainLayout
        try require(remote.setback>=0.45 && remote.cross != fixed.cross && remote.finalInput==fixed.finalInput && remote.finalOutput==fixed.finalOutput,"Side shafts lost their sprocket attachment.")
        for link in [ShaftLink.left,.right] {
            store.routeLink=link;store.addShaftJoint()
            let direct=store.design.drivetrainLayout.shaft(link)
            try require(direct.guides.count==1,"Side shaft has no room for a joint.")
            store.moveShaftJoint(0,to:direct.points[1]+SIMD3(0,0.07,0))
            let changed=store.design.drivetrainLayout.shaft(link)
            try require(changed.start==direct.start && changed.end==direct.end && changed.jointAngle>direct.jointAngle,"Side shaft edit changed its flanges.")
        }
        let routed=store.design
        let mesh=DrivetrainMesh.shaft(routed)
        try require(mesh.vertices.allSatisfy{finite($0.position) && finite($0.normal)},"Jointed shafts generated invalid mesh vertices.")
        let loaded=try DesignArchive.decode(DesignArchive.encode(routed))
        try require(loaded==routed,"Saved side routes changed on decode.")
        try require(loaded.engineRange() != nil,"Routing left no place for the engine.")
        var reopened=loaded;reopened.containEngine()
        try require(reopened==loaded,"Reopening the routed design moved the engine.")
        store.changeSetback(0)
        try require(store.design.drivetrainLayout.shaft(.right).guides.isEmpty,"Removing side shafts left a floating joint.")
        store.changeSetback(remote.setback)
        try require(store.design==routed,"Refitting the side shafts lost the custom routes.")
    }
    store.cutaway=false
    try require(store.routeLink==nil,"Invisible shaft handles stayed active with the roof on.")
}

/// A new design starts with an empty hull. Parts go in one at a time and shafts run only where the player runs them, from
/// the panel or by dragging between flanges in the cutaway, with undo. Older saves open fully built, and the propeller
/// shaft starts on the face of the engine's output flange.
private func checkFitting() throws {
    let empty = VehicleDesign(), bare = empty.drivetrainLayout
    try require(empty.powertrain.fitted.isEmpty && empty.powertrain.shafts.isEmpty && bare.parts.isEmpty && bare.connected.isEmpty,
                "A new design came with a power train.")
    try require(DrivetrainMesh.mesh(empty).vertices.isEmpty && DrivetrainMesh.shaft(empty).vertices.isEmpty, "An empty hull drew a power train.")
    try require(empty.powertrain.driveGap != nil && Readouts.of(.finalDrive,empty).contains { $0.title == "Sprockets" && $0.warning != nil },
                "An empty hull claims to drive its sprockets.")

    // Saves from before parts could be left out open with everything fitted and joined.
    guard var root = try JSONSerialization.jsonObject(with:DesignArchive.encode(empty)) as? [String:Any], var design = root["design"] as? [String:Any],
          var power = design["powertrain"] as? [String:Any] else { throw RangeError.message("The archive's layout changed.") }
    power.removeValue(forKey:"fitted"); power.removeValue(forKey:"shafts")
    design["powertrain"] = power; root["design"] = design; root["format"] = 6
    let legacy = try DesignArchive.decode(JSONSerialization.data(withJSONObject:root))
    try require(legacy.powertrain == Powertrain.complete, "An older save lost its fitted train.")

    // The engine goes in first; a shaft needs a part at each end.
    let store = WorkshopStore(), undo = UndoManager()
    undo.groupsByEvent = false
    func step(_ action: () -> Void) { undo.beginUndoGrouping(); action(); undo.endUndoGrouping() }
    store.select(Component.engine)
    try require(store.cutaway && store.design == empty, "Opening the engine area changed the empty hull.")
    step { store.fitPart(.engine,undo:undo) }
    try require(store.design.powertrain.fitted == [.engine], "Fitting the engine fitted something else.")
    step { store.connect(.propeller,undo:undo) }
    try require(store.design.powertrain.shafts.isEmpty, "A shaft was run to a gearbox that is not there.")
    step { store.fitPart(.gearbox,undo:undo) }
    let fitted = store.design
    var settled = fitted; settled.containEngine()
    try require(fitted.powertrain.fitted == [.engine,.gearbox] && fitted.powertrain.shafts.isEmpty && settled == fitted,
                "Fitting the gearbox joined it up or left the engine in its way.")
    try require(Readouts.of(.engine,fitted).first?.warning != nil && Readouts.of(.gearbox,fitted).first?.warning != nil,
                "Unconnected parts did not say so.")

    // Pulling a shaft from the engine's flange onto the gearbox's runs it; letting go anywhere else does nothing.
    let l = fitted.drivetrainLayout
    let projection = DeckProjection(camera:WorkshopCamera().camera(lensShift:0.09),size:CGSize(width:1200,height:800),flipped:false)
    guard let a = projection.screen(V3(l.engineOutput)), let b = projection.screen(V3(l.gearboxInput)) else {
        throw RangeError.message("The flanges are outside the test camera.")
    }
    let tool = EngineTool()
    tool.update(store:store,projection:projection,hover:nil)
    try require(tool.mouseDown(at:a,store:store,projection:projection), "The engine's free flange could not be picked.")
    _ = tool.mouseDragged(at:CGPoint(x:a.x+60,y:a.y+80),free:false,store:store,projection:projection)
    step { _ = tool.mouseUp(store:store,undo:undo,projection:projection) }
    try require(store.design == fitted, "A shaft let go away from any flange was run anyway.")
    try require(tool.mouseDown(at:a,store:store,projection:projection), "The engine's free flange could not be picked again.")
    _ = tool.mouseDragged(at:CGPoint(x:(a.x+b.x)/2,y:(a.y+b.y)/2),free:false,store:store,projection:projection)
    _ = tool.mouseDragged(at:CGPoint(x:b.x+5,y:b.y-4),free:false,store:store,projection:projection)
    step { _ = tool.mouseUp(store:store,undo:undo,projection:projection) }
    let joined = store.design
    try require(joined.powertrain.isConnected(.propeller) && joined.powertrain.engine == fitted.powertrain.engine,
                "Dragging between the flanges ran no shaft, or moved the engine.")
    try require(!DrivetrainMesh.shaft(joined).vertices.isEmpty && Readouts.of(.gearbox,joined).first?.warning == nil, "The new shaft was not drawn.")
    undo.undo(); try require(store.design == fitted, "Undo kept the shaft.")
    undo.redo(); try require(store.design == joined, "Redo lost the shaft.")

    // Taking the gearbox out takes its shaft and the shaft's route with it; undo puts all three back.
    store.editShaftRoutes(.propeller); store.addShaftJoint()
    let routed = store.design
    try require(store.routeLink == .propeller && routed.drivetrainLayout.shaft(.propeller).guides.count == 1, "The new shaft could not be routed.")
    step { store.removePart(.gearbox,undo:undo) }
    try require(store.design.powertrain.fitted == [.engine] && store.design.powertrain.shafts.isEmpty && store.design.powertrain.shaftRouting == nil &&
                store.routeLink == nil, "Removing the gearbox left its shaft behind.")
    undo.undo(); try require(store.design == routed, "Undo did not refit the gearbox with its routed shaft.")

    // The rest of the train: the side shafts are short couplings with the transmission in its stock place, and drawn only
    // once run. With every shaft in, the engine drives the sprockets.
    step { store.fitPart(.steering,undo:undo) }
    step { store.fitPart(.finalDrive,undo:undo) }
    let unjoined = store.design.powertrain
    try require(unjoined.driveGap != nil && Readouts.of(.steering,store.design).contains { $0.title == "Outputs" && $0.warning != nil },
                "Unjoined steering units did not say so.")
    let loose = DrivetrainMesh.mesh(store.design).vertices.count
    step { store.connect(.left,undo:undo) }
    try require(DrivetrainMesh.mesh(store.design).vertices.count > loose, "The left coupling was not drawn.")
    step { store.connect(.right,undo:undo) }
    try require(store.design.powertrain.driveGap == nil && Readouts.of(.finalDrive,store.design).contains { $0.title == "Top speed" },
                "A joined-up train does not drive the sprockets.")
    try require(try DesignArchive.decode(DesignArchive.encode(store.design)) == store.design, "A fitted train did not save and reopen.")

    // The shaft's first flange sits on the engine's output flange, with nothing of the engine past it round the shaft.
    let full = VehicleDesign.complete, fl = full.drivetrainLayout, out = fl.engineOutput
    let outward: Double = fl.gearboxInput.x > out.x ? 1 : -1
    let engine = EngineMesh.mesh(full).vertices.map { SIMD3<Double>($0.position) }
    try require(engine.contains { abs($0.x-out.x) < 0.001 && hypot($0.y-out.y,$0.z-out.z) < 0.09 }, "The propeller shaft does not start on the engine's flange.")
    try require(!engine.contains { hypot($0.y-out.y,$0.z-out.z) < 0.06 && outward*($0.x-out.x) > 0.001 }, "The engine reaches past its own output flange.")
}

/// Selecting a part centres the orbit on it, framed and looking down over the hull sides; orbiting still works during the
/// glide; another part glides straight there; deselecting comes back to the vehicle's middle at the zoom from before.
private func checkCameraFocus() throws {
    var d=VehicleDesign.complete
    try require(d.addCutout(),"No room for camera test mount.")
    let interior=HullInterior(d)
    for part in Component.train {
        guard let f = CameraFocus.of(d,part:part,mount:nil) else { throw RangeError.message("The fitted \(part.title.lowercased()) has no camera focus.") }
        try require(abs(Double(f.centre.z)) < d.hull.upperWidth/2 && Double(f.centre.y) > interior.floorHeight && Double(f.centre.y) < interior.ceiling &&
                    f.radius > 0.1 && f.radius < 3, "The \(part.title.lowercased())'s camera focus is outside the hull.")
    }
    // Every part inside the hull is seen through the open roof, starting from either side of the vehicle and with the
    // sprockets at either end.
    var rear = d; rear.runningGear.sprocket = .rear; rear.containEngine()
    for vehicle in [d,rear] {
        let inside = HullInterior(vehicle), roof = inside.bounds(at:inside.ceiling)
        for part in Component.train {
            guard let f = CameraFocus.of(vehicle,part:part,mount:nil) else { continue }
            for yaw in [WorkshopCamera().orbit.yaw,-WorkshopCamera().orbit.yaw,.pi-WorkshopCamera().orbit.yaw] {
                var view = WorkshopCamera(); view.orbit.yaw = yaw
                view.follow(f); for _ in 0..<20 { view.step(0.05) }
                let eye = SIMD3<Double>(view.camera(lensShift:0).eye), centre = SIMD3<Double>(f.centre)
                let t = (inside.ceiling-centre.y)/(eye.y-centre.y), p = centre+(eye-centre)*t
                try require(eye.y > inside.ceiling && t > 0 && t < 1 && p.x > roof.rear && p.x < roof.front && abs(p.z) < roof.half,
                            "The view of the \(part.title.lowercased()) looks through the hull, not the open roof.")
            }
        }
    }

    var camera = WorkshopCamera(), plain = WorkshopCamera()
    let home = camera.orbit
    guard let engine = CameraFocus.of(d,part:.engine,mount:nil), let gearbox = CameraFocus.of(d,part:.gearbox,mount:nil),
          let ring = CameraFocus.of(d,part:nil,mount:0) else { throw RangeError.message("A selected part has no camera focus.") }
    func settle() { for _ in 0..<20 { camera.step(0.05) } }
    camera.follow(engine); plain.follow(engine)
    for _ in 0..<4 { camera.step(0.05) }
    try require(camera.isGliding, "The camera jumped instead of gliding to the engine.")
    camera.orbit.orbit(yaw:0.5,pitch:0)
    settle(); for _ in 0..<24 { plain.step(0.05) }
    try require(!camera.isGliding && simd_distance(camera.orbit.target,engine.centre) < 1e-3 && camera.orbit.distance < home.distance &&
                camera.orbit.pitch >= WorkshopCamera.insidePitch-1e-4 && abs(camera.orbit.yaw-(plain.orbit.yaw+0.5)) < 1e-4,
                "Selecting the engine did not centre the orbit on it, look over the hull sides, or keep the orbit made during the glide.")
    camera.follow(gearbox); settle()
    try require(simd_distance(camera.orbit.target,gearbox.centre) < 1e-3, "Selecting the gearbox did not move the orbit to it.")
    camera.follow(nil); settle()
    try require(simd_distance(camera.orbit.target,WorkshopCamera.homeView.target) < 1e-3 && abs(camera.orbit.distance-home.distance) < 1e-3 &&
                abs(camera.orbit.pitch-home.pitch) < 1e-4, "Deselecting did not bring the camera back to the vehicle at its old zoom and tilt.")
    let yawBefore = camera.orbit.yaw
    camera.follow(ring); settle()
    try require(simd_distance(camera.orbit.target,ring.centre) < 1e-3 && abs(camera.orbit.pitch-home.pitch) < 1e-4 && abs(camera.orbit.yaw-yawBefore) < 1e-5,
                "Selecting a cutout did not centre the orbit on it, or swung the view.")

    // The store: an unfitted part gives nothing to orbit, a fitted one does, and deselecting lets go but keeps the page.
    let store = WorkshopStore()
    store.select(Component.gearbox)
    try require(store.focusedPart == .gearbox && CameraFocus.of(store.design,part:store.focusedPart,mount:store.focusedMount) == nil,
                "An unfitted gearbox was given a camera focus.")
    store.design = d
    try require(CameraFocus.of(store.design,part:store.focusedPart,mount:store.focusedMount)?.key == .part(.gearbox), "The fitted gearbox has no focus.")
    store.deselect()
    try require(store.focusedPart == nil && store.component == .gearbox, "Deselecting kept the focus or changed the page.")
    store.selectMount(0)
    try require(store.focusedMount == 0 && store.focusedPart == nil, "Selecting a cutout did not focus it.")
    store.deselect()
    try require(store.focusedMount == nil, "Deselecting kept the cutout's focus.")
}
