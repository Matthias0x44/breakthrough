import Foundation
import simd
import BTCore
import BTDesign

private func require(_ condition: Bool,_ message: @autoclosure () -> String) throws {
    if !condition { throw RangeError.message(message()) }
}

/// Engines of every kind: power worked out from their parameters, layouts assembled from modular assets that match their
/// meshes, the historical templates, and placement on the hull floor.
func checkEngine() throws -> String {
    let blank = VehicleDesign.complete

    // Stock engine: the V12 diesel at about 550 hp, with the torque rising as speed falls, laid out as the original.
    let stock = EnginePerformance(blank.powertrain.engine)
    try require(stock.rated.power > 500 && stock.rated.power < 600, "The stock V12 makes \(Int(stock.rated.power)) hp.")
    try require(stock.torqueRise > 1.03, "The stock V12 has no torque rise (\(stock.torqueRise)).")
    try require(stock.reliability >= 0.7 && stock.rated.peakPressure < BlockMaterial.aluminium.pressureLimit && stock.smoke == .clean,
                "The stock V12 is \(stock.reliabilityTitle.lowercased()) at \(Int(stock.rated.peakPressure)) bar: \(stock.concerns).")
    try require(blank.powertrain.engine.designation == "V12 diesel", "The stock engine is called \(blank.powertrain.engine.designation).")
    let stockLayout = EngineLayout(blank.powertrain.engine), sg = stockLayout.geometry
    for (name,value,expected) in [("block half-length",sg.blockHalf,0.615),("output face",stockLayout.outputFace,-0.795),
                                  ("rear",stockLayout.rear,-0.96),("front",stockLayout.front,0.80),("crank height",stockLayout.crankHeight,0.365),
                                  ("pump height",sg.pumpFrame.origin.z,0.12/sin(Double.pi/6)+0.10)] {
        try require(abs(value-expected) < 0.002, "The stock V12's \(name) moved to \(value) (was \(expected)).")
    }
    try require(stock.mass > 800 && stock.mass < 920, "The stock V12 weighs \(Int(stock.mass)) kg.")

    // Every choice is a trade: each of these gains power and pays for it somewhere else.
    func engine(_ change: (inout Engine) -> Void) -> EnginePerformance { var e = Engine(); change(&e); e.normalise(); return EnginePerformance(e) }
    let rich = engine { $0.fuelling = 18 }
    try require(rich.rated.power > stock.rated.power && rich.smoke != .clean, "Richer fuelling should add power and smoke.")
    let turbo = engine { $0.aspiration = .turbocharged; $0.boost = 1.0 }
    try require(turbo.rated.power > stock.rated.power*1.3 && turbo.torqueRise < stock.torqueRise && turbo.mass > stock.mass,
                "A turbo should add power, weight and lag.")
    let pushed = engine { $0.aspiration = .intercooled; $0.boost = 2.0 }
    try require(pushed.rated.peakPressure > BlockMaterial.aluminium.pressureLimit && !pushed.concerns.isEmpty,
                "High boost on an aluminium block went unflagged.")
    let iron = engine { $0.aspiration = .intercooled; $0.boost = 2.0; $0.block = .castIron }
    try require(iron.mass > pushed.mass && iron.reliability > pushed.reliability, "A cast-iron block should be heavier and tougher.")
    let fast = engine { $0.ratedSpeed = 3200 }
    try require(fast.rated.pistonSpeed > stock.rated.pistonSpeed && fast.reliability < stock.reliability,
                "Revving harder should wear the engine.")
    let twoValve = engine { $0.valves = .two }
    try require(twoValve.rated.power < stock.rated.power && twoValve.mass < stock.mass, "Two valves should breathe worse and weigh less.")
    let prechamber = engine { $0.combustion = .prechamber; $0.compression = 20 }
    try require(prechamber.rated.specificFuel > stock.rated.specificFuel, "Pre-chamber injection should burn more fuel.")
    let petrol = engine { $0.fuel = .petrol }
    try require(petrol.mass < stock.mass && petrol.rated.specificFuel > stock.rated.specificFuel && petrol.fireRisk > stock.fireRisk,
                "A petrol V12 should be lighter, thirstier and more flammable.")
    let knocking = engine { $0.fuel = .petrol; $0.compression = 9; $0.octane = 60 }
    try require((knocking.knockMargin ?? 0) < 0 && knocking.rated.power < engine { $0.fuel = .petrol; $0.compression = 9; $0.octane = 100 }.rated.power,
                "High compression on low-octane petrol should knock and lose power.")
    let airCooled = engine { $0.cooling = .air }
    try require(airCooled.rated.fanPower > 5 && airCooled.rated.power < stock.rated.power, "Air cooling should spend power on fans.")
    let twoStroke = engine { $0.cycle = .twoStroke; $0.aspiration = .supercharged }
    try require(twoStroke.rated.power > stock.rated.power && twoStroke.rated.specificFuel > stock.rated.specificFuel,
                "A two-stroke should make more power for its size and burn more fuel.")
    let twin = engine { $0.twin = true }
    try require(abs(twin.rated.power-2*stock.rated.power) < stock.rated.power*0.05 && twin.mass > 2*stock.mass,
                "A twin installation should double the power and more than double the mass.")
    let uneven = engine { $0.bankAngle = 90 }, inline = engine { $0.arrangement = .inline; $0.perBank = 4 }
    try require(stock.firing?.isEven == true && uneven.firing?.isEven == false && inline.balance < stock.balance,
                "A 60° V12 should fire evenly and run smoothly, a 90° V12 unevenly, an inline 4 shake.")
    let turbine = engine { $0.arrangement = .turbine }
    try require(turbine.torqueRise > 1.6 && (turbine.idleFuel ?? 0) > 0.1, "A gas turbine should have a steep torque rise and idle thirstily.")
    try require(engine { $0.arrangement = .turbine; $0.recuperator = true }.rated.specificFuel < engine { $0.arrangement = .turbine; $0.recuperator = false }.rated.specificFuel,
                "A recuperator should save fuel.")

    // The templates come out near the engines they stand for.
    let targets: [EngineTemplate: ClosedRange<Double>] = [
        .greatWarSleeve:90...160, .sideValveV8s:220...330, .flatFour:60...120, .wartimePetrolV12:260...340, .aeroV12:540...680,
        .radialNine:300...460, .broadArrow:330...480, .stockDiesel:500...600, .twinTwoStroke:330...450, .airCooledDiesel:650...820,
        .verticalOpposed:600...780, .horizontalOpposed:640...780, .flatTwelve:600...820, .multiFuelV10:660...880, .twinTurboV12:1380...1620,
        .simpleTurbine:900...1150, .recuperatedTurbine:1400...1650]
    let report = EngineTemplate.allCases.map { t -> String in
        let e = t.engine(), perf = EnginePerformance(e)
        return "\(t.rawValue) \(Int(perf.rated.power)) hp \(Int(perf.mass)) kg \(String(format:"%.2f",perf.reliability)) \(e.designation) \(perf.concerns.prefix(2))"
    }
    if ProcessInfo.processInfo.environment["ENGINE_REPORT"] != nil { print(report.joined(separator:"\n")) }
    for t in EngineTemplate.allCases {
        let e = t.engine(), perf = EnginePerformance(e), hp = perf.rated.power, layout = EngineLayout(e)
        try require(targets[t]!.contains(hp), "The \(t.title) template makes \(Int(hp)) hp, not \(targets[t]!).")
        try require(perf.reliability >= 0.5, "The \(t.title) template is \(perf.reliabilityTitle.lowercased()): \(perf.concerns).")
        try require(!layout.modules.isEmpty && layout.mesh.triangleCount > 1500, "The \(t.title) template built only \(layout.mesh.triangleCount) triangles.")
        try require(t.engine(at:blank.powertrain.engine).position == blank.powertrain.engine.position, "A template moved the engine.")
    }

    // Every arrangement, cycle, fuel, cooling and air supply assembles: modules match their meshes and stand inside the envelope.
    var layouts = 0, modules = 0
    for a in EngineArrangement.allCases {
        for variant in 0..<6 {
            var e = Engine(); e.arrangement = a
            e.cycle = variant % 2 == 1 ? .twoStroke : .fourStroke
            e.scavenging = variant % 4 == 1 ? .loop : .uniflow
            e.fuel = [Fuel.diesel,.petrol,.multifuel][variant % 3]
            e.petrolFeed = variant % 4 == 2 ? .injection : .carburettor
            e.cooling = variant % 3 == 2 ? .air : .liquid
            e.aspiration = Aspiration.allCases[variant % 4]
            e.valvetrain = Valvetrain.allCases[variant % 5]
            e.twin = variant == 5
            e.recuperator = variant % 2 == 0
            if a == .radial { e.rows = 1+variant % 2 }
            e.normalise()
            let layout = EngineLayout(e), env = layout.envelope, size = env.max-env.min
            layouts += 1; modules += layout.modules.count
            let expected = EngineLayout.parts(layout.geometry).count*e.units+(e.units == 2 ? 1 : 0)+e.units
            try require(layout.modules.count == expected, "\(e.designation) built \(layout.modules.count) of \(expected) modules.")
            try require(size.x > 0.3 && size.y > 0.5 && size.z > 0.3 && size.x < 3.6 && size.y < 3.6 && size.z < 2.4,
                        "\(e.designation) (\(a), variant \(variant)) has an envelope of \(size).")
            try require(layout.outputFace < 0 && layout.crankHeight > 0.1 && layout.rear <= layout.outputFace,
                        "\(e.designation) has its output at \(layout.outputFace) and its crank \(layout.crankHeight) m up.")
            for m in layout.modules {
                try require(all(m.box.min .<= m.box.max) && m.box.min.x.isFinite && m.box.max.z.isFinite, "\(e.designation)'s \(m.part.title) has a broken box.")
                for v in layout.mesh.vertices[m.vertices] {
                    let p = SIMD3<Double>(v.position)
                    try require(all(p .>= m.box.min-1e-4) && all(p .<= m.box.max+1e-4) && v.normal.x.isFinite,
                                "\(e.designation)'s \(m.part.title) has a vertex outside its box.")
                }
            }
        }
    }

    // Random engines across the whole parameter space stay finite and keep a sane layout.
    let engineParameters = ParameterCatalog.groups(for:.engine).flatMap(\.parameters).filter { $0.id != "engine.position" && $0.id != "engine.lateral" }
    var seeded = Lcg(seed:44)
    for n in 0..<300 {
        var d = blank
        for p in engineParameters {
            let r = p.range(in:d)
            p.set(r.lowerBound+(r.upperBound-r.lowerBound)*seeded.next(),in:&d)
        }
        let e = d.powertrain.engine, perf = EnginePerformance(e)
        for point in perf.curve {
            for v in [point.power,point.torque,point.bmep,point.peakPressure,point.exhaustTemperature,point.specificFuel,point.fanPower] {
                try require(v.isFinite, "An engine with \(e) gives a non-finite curve.")
            }
        }
        try require(perf.mass.isFinite && perf.mass > 40 && perf.reliability.isFinite, "\(e.designation) weighs \(perf.mass) kg.")
        guard n % 3 == 0 else { continue }
        let layout = EngineLayout(e), box = layout.envelope, size = box.max-box.min
        try require(size.x > 0.2 && size.y > 0.3 && size.z > 0.2 && size.x < 4.5 && size.y < 4 && size.z < 3,
                    "\(e.designation) has an envelope of \(size).")
        try require(layout.mesh.vertices.allSatisfy { $0.position.x.isFinite && $0.position.z.isFinite }, "\(e.designation) has a non-finite vertex.")
    }

    // The engine's parts stay inside the boxes placement and picking use, wherever it sits and whichever way it faces.
    var meshes = 0, triangles = 0
    for (aspiration,sprocket) in [(Aspiration.natural,SprocketPosition.front),(.supercharged,.rear),(.turbocharged,.front),(.intercooled,.rear)] {
        var d = blank
        d.powertrain.engine.aspiration = aspiration; d.runningGear.sprocket = sprocket
        d.powertrain.engine.bankAngle = aspiration == .intercooled ? 90 : 60
        d.powertrain.engine.valves = aspiration == .supercharged ? .two : .four
        d.containEngine()
        let placed = d.enginePlacement, envelope = placed.vehicle(placed.layout.envelope)
        let mesh = EngineMesh.mesh(d)
        meshes += 1; triangles += mesh.triangleCount
        try require(mesh.triangleCount > 2000, "The \(aspiration) engine has only \(mesh.triangleCount) triangles.")
        for v in mesh.vertices {
            let p = SIMD3<Double>(Double(v.position.x),Double(v.position.y),Double(v.position.z))
            try require(v.position.x.isFinite && v.normal.x.isFinite && v.normal.y.isFinite && v.normal.z.isFinite,
                        "The \(aspiration) engine has a non-finite vertex.")
            try require(all(p .>= envelope.min-0.03) && all(p .<= envelope.max+0.03),
                        "The \(aspiration) engine has a part at \(p), outside its envelope \(envelope.min)…\(envelope.max).")
        }
        // The output flange faces the drive sprockets.
        let flange = placed.vehicle(SIMD3(0,placed.layout.outputFace,0)).x
        try require((flange > d.powertrain.engine.position) == (sprocket == .front), "The output faces away from the sprockets.")
        // It stands on the floor plate.
        let lowest = placed.layout.boxes.map { placed.vehicle($0).min.y }.min() ?? 0
        try require(abs(lowest-HullInterior(d).floorHeight) < 0.02, "The engine floats \(lowest-HullInterior(d).floorHeight) m off the floor.")
    }

    // The interior matches the hull the workshop draws, for plain and reshaped hulls.
    var shaped = blank
    var form = BodyForm(); form.foot.front = 0.86; form.foot.width = 0.9; form.crown.rear = 0.9; form.crown.width = 0.92; form.shoulderHeight = 0.6
    shaped.hull.form = form
    for d in [blank,shaped] {
        let interior = HullInterior(d), rings = FormGeometry.rings(d,.hull)
        for (ring,section) in [(rings[0],interior.floor),(rings[2],interior.roof)] {
            let xs = ring.map { Double($0.x) }, zs = ring.map { Double($0.z) }, y = Double(ring[0].y)
            try require(abs((xs.max() ?? 0)-section.front) < 1e-3 && abs((xs.min() ?? 0)+section.rear) < 1e-3 &&
                        abs((zs.max() ?? 0)-section.half) < 1e-3 && abs(y-section.y) < 1e-3,
                        "The engine's idea of the hull differs from the drawn hull at \(section.y) m.")
        }
    }

    // Placement: snapping to the floor centroid and the centreline, clamping at the hull walls.
    var placed = blank
    let centroid = HullInterior(placed).centroid
    guard let range = placed.engineRange() else { throw RangeError.message("The stock engine does not fit the stock hull.") }
    try require(range.x.contains(placed.powertrain.engine.position) && placed.engineFit().roofClearance > 0,
                "The stock engine starts outside its range or through the roof.")
    let snapped = placed.moveEngine(to:SIMD2(centroid+0.06,-0.05),snap:EngineTool.snap)
    try require(snapped.centreline && placed.powertrain.engine.lateral == 0, "The engine did not snap to the centreline.")
    try require(snapped.centroid == range.x.contains(centroid), "The engine snapped to the centroid wrongly.")
    if range.x.contains(centroid) { try require(placed.powertrain.engine.position == centroid, "The engine missed the centroid.") }
    let free = placed.moveEngine(to:SIMD2(range.x.lowerBound+0.2,0.05),snap:0)
    try require(!free.centroid && !free.centreline, "A free move snapped.")
    if range.z.contains(0.05) { try require(abs(placed.powertrain.engine.lateral-0.05) < 1e-9, "A free move did not land where it was put.") }
    placed.moveEngine(to:SIMD2(100,100),snap:EngineTool.snap)
    try require(abs(placed.powertrain.engine.position-range.x.upperBound) < 1e-9 && abs(placed.powertrain.engine.lateral-range.z.upperBound) < 1e-9,
                "The engine was pushed through the hull wall.")
    var narrow = placed
    narrow.hull.length -= 1.2
    narrow.containEngine()
    if let r = narrow.engineRange() { try require(r.x.contains(narrow.powertrain.engine.position), "A shorter hull left the engine outside.") }

    // A turret basket over the engine is flagged.
    var crowded = blank
    try require(crowded.addCutout(),"Failed to add test basket.")
    crowded.turret.ring.center = SIMD2(crowded.powertrain.engine.position,0)
    crowded.turret.basket.depth = crowded.hull.height
    try require(!crowded.engineFit().fouledTurrets.isEmpty, "A turret basket sitting on the engine went unflagged.")

    // Engines saved before these parameters existed open as the stock engine; the old bank choice becomes an angle.
    try require(try JSONDecoder().decode(Engine.self,from:Data("{}".utf8)) == Engine(), "An old engine did not open as stock.")
    try require(try JSONDecoder().decode(Engine.self,from:Data(#"{"bank":"wide"}"#.utf8)).bankAngle == 90, "An old wide vee did not open at 90°.")
    var radial = blank; radial.powertrain.engine = EngineTemplate.radialNine.engine(at:blank.powertrain.engine)
    try require(try DesignArchive.decode(DesignArchive.encode(radial)) == radial, "A radial engine did not read back identically.")
    var archived = blank; archived.powertrain.engine.boost = 1.4; archived.powertrain.engine.aspiration = .turbocharged
    try require(try DesignArchive.decode(DesignArchive.encode(archived)) == archived, "An engine did not read back identically.")

    return "V12 at \(Int(stock.rated.power)) hp stock, trade-offs, \(EngineTemplate.allCases.count) templates on target, \(layouts) layouts (\(modules) modules) inside their boxes, 300 random engines, \(meshes) placed meshes (\(triangles.formatted()) triangles), hull interior, snapping and clamping"
}

/// A small fixed-seed generator so the random engines are the same on every run.
private struct Lcg {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11)/Double(1 << 53)
    }
}
