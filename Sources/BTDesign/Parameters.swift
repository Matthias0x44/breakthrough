import Foundation

// MARK: - What the parameters toolbox can select

/// The top row of the parameters toolbox.
public enum DesignArea: String, CaseIterable, Titled {
    case runningGear, hull, sponsons, turret, powertrain
    public var title: String { ["Running gear","Hull","Sponsons","Turret","Engine"][Self.allCases.firstIndex(of:self)!] }
    public var components: [Component] { Component.allCases.filter { $0.area == self } }
}

/// One selectable piece of the design. Areas with more than one component show them as a second row.
public enum Component: String, CaseIterable, Codable, Titled {
    case runningGear
    case upperGlacis, lowerGlacis, sides, roof, rear, floor
    case sponsons
    case turretRing, turretBasket
    /// The gearbox is one assembly with its clutch: the clutch's settings head its parameters.
    case engine, gearbox, steering, finalDrive
    /// The parts of the power train, from the engine to the sprockets.
    public static let train: [Component] = [.engine,.gearbox,.steering,.finalDrive]

    public var area: DesignArea {
        switch self {
        case .runningGear: return .runningGear
        case .upperGlacis, .lowerGlacis, .sides, .roof, .rear, .floor: return .hull
        case .sponsons: return .sponsons
        case .turretRing, .turretBasket: return .turret
        case .engine, .gearbox, .steering, .finalDrive: return .powertrain
        }
    }
    public var hullPart: HullPart? { HullPart(rawValue:rawValue) }
    public var title: String {
        if let hullPart { return hullPart.title }
        switch self {
        case .runningGear: return "Running gear"
        case .sponsons: return "Sponsons"
        case .turretRing: return "Ring"
        case .turretBasket: return "Basket"
        case .engine: return "Engine"
        case .gearbox: return "Gearbox"
        case .steering: return "Steering"
        case .finalDrive: return "Final drive"
        default: return rawValue
        }
    }
}

// MARK: - Parameters

/// One editable value. Every kind is edited as a Double: counts are whole numbers, choices are an
/// index into `options`, toggles are 0 or 1. Setting a value clamps it to the range and snaps it to the step.
public struct Parameter: Identifiable {
    public enum Kind { case number, count, choice, toggle }
    public let id: String, title: String, help: String
    public let kind: Kind
    /// The widest the value ever goes. `range(in:)` narrows it to what the design allows, such as a vee's bank angles.
    public let range: ClosedRange<Double>, step: Double
    /// Shown value = stored value × scale, e.g. metres stored and millimetres shown.
    public let unit: String, scale: Double, decimals: Int
    public let options: [String]
    private let read: (VehicleDesign) -> Double
    private let write: (inout VehicleDesign, Double) -> Void
    private let available: (VehicleDesign) -> Bool
    private var bounds: ((VehicleDesign) -> ClosedRange<Double>)? = nil
    private var label: ((VehicleDesign) -> String)? = nil
    /// Rows that mean nothing for the design as it stands are left out, rather than shown greyed.
    public private(set) var hidesWhenUnavailable = false

    public func value(in design: VehicleDesign) -> Double { read(design) }
    public func isAvailable(in design: VehicleDesign) -> Bool { available(design) }
    public func title(in design: VehicleDesign) -> String { label?(design) ?? title }
    public func range(in design: VehicleDesign) -> ClosedRange<Double> {
        guard let r = bounds?(design) else { return range }
        let lo = min(max(range.lowerBound,r.lowerBound),range.upperBound)
        return lo...max(lo,min(range.upperBound,r.upperBound))
    }
    public func set(_ value: Double, in design: inout VehicleDesign) { write(&design,snapped(value,in:design)) }
    public func snapped(_ value: Double) -> Double { Self.snap(value,range,step) }
    public func snapped(_ value: Double,in design: VehicleDesign) -> Double { Self.snap(value,range(in:design),step) }
    private static func snap(_ value: Double,_ range: ClosedRange<Double>,_ step: Double) -> Double {
        let v = min(max(value,range.lowerBound),range.upperBound)
        return min(max((v/step).rounded()*step,range.lowerBound),range.upperBound)
    }

    /// The same parameter, its limits following the design.
    public func within(_ f: @escaping (VehicleDesign) -> ClosedRange<Double>) -> Parameter { var p = self; p.bounds = f; return p }
    /// The same parameter, its name following the design.
    public func titled(_ f: @escaping (VehicleDesign) -> String) -> Parameter { var p = self; p.label = f; return p }
    /// The same parameter, left out while it is unavailable.
    public var hiddenWhenUnavailable: Parameter { var p = self; p.hidesWhenUnavailable = true; return p }
    public func text(_ value: Double) -> String {
        switch kind {
        case .toggle: return value >= 0.5 ? "On" : "Off"
        case .choice: return options[min(max(Int(value.rounded()),0),options.count-1)]
        case .count: return unit.isEmpty ? "\(Int(value.rounded()))" : "\(Int(value.rounded())) \(unit)"
        case .number:
            let shown = String(format:"%.\(decimals)f",value*scale)
            return unit.isEmpty ? shown : (unit == "°" || unit.hasPrefix(":") ? shown+unit : "\(shown) \(unit)")
        }
    }
    /// Parses typed text in the shown units, e.g. "750" for a wheel diameter shown in millimetres.
    public func parse(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in:.whitespaces).replacingOccurrences(of:unit,with:"").replacingOccurrences(of:",",with:".")
        guard let shown = Double(cleaned.trimmingCharacters(in:.whitespaces)) else { return nil }
        return kind == .number ? shown/scale : shown
    }

    public static func number(_ id: String,_ title: String,_ path: WritableKeyPath<VehicleDesign,Double>,_ range: ClosedRange<Double>,step: Double,
                              unit: String,scale: Double = 1,decimals: Int = 0,help: String,when available: @escaping (VehicleDesign) -> Bool = { _ in true }) -> Parameter {
        Parameter(id:id,title:title,help:help,kind:.number,range:range,step:step,unit:unit,scale:scale,decimals:decimals,options:[],
                  read:{ $0[keyPath:path] },write:{ $0[keyPath:path] = $1 },available:available)
    }
    public static func count(_ id: String,_ title: String,_ path: WritableKeyPath<VehicleDesign,Int>,_ range: ClosedRange<Int>,
                             unit: String = "",help: String,when available: @escaping (VehicleDesign) -> Bool = { _ in true }) -> Parameter {
        Parameter(id:id,title:title,help:help,kind:.count,range:Double(range.lowerBound)...Double(range.upperBound),step:1,unit:unit,scale:1,decimals:0,options:[],
                  read:{ Double($0[keyPath:path]) },write:{ $0[keyPath:path] = Int($1.rounded()) },available:available)
    }
    public static func choice<E: CaseIterable & Titled & Equatable>(_ id: String,_ title: String,_ path: WritableKeyPath<VehicleDesign,E>,
                                                                     help: String,when available: @escaping (VehicleDesign) -> Bool = { _ in true }) -> Parameter {
        let all = Array(E.allCases)
        return Parameter(id:id,title:title,help:help,kind:.choice,range:0...Double(all.count-1),step:1,unit:"",scale:1,decimals:0,options:all.map(\.title),
                         read:{ Double(all.firstIndex(of:$0[keyPath:path]) ?? 0) },
                         write:{ $0[keyPath:path] = all[min(max(Int($1.rounded()),0),all.count-1)] },available:available)
    }
    public static func toggle(_ id: String,_ title: String,_ path: WritableKeyPath<VehicleDesign,Bool>,help: String,
                              when available: @escaping (VehicleDesign) -> Bool = { _ in true }) -> Parameter {
        Parameter(id:id,title:title,help:help,kind:.toggle,range:0...1,step:1,unit:"",scale:1,decimals:0,options:[],
                  read:{ $0[keyPath:path] ? 1 : 0 },write:{ $0[keyPath:path] = $1 >= 0.5 },available:available)
    }
}

public struct ParameterGroup: Identifiable {
    public let title: String, parameters: [Parameter]
    public var id: String { title }
}

// MARK: - The parameters each component shows

public enum ParameterCatalog {
    public static func groups(for component: Component) -> [ParameterGroup] {
        if let part = component.hullPart { return [plate(part),dimensions] }
        switch component {
        case .runningGear: return runningGear
        case .sponsons: return sponsons
        case .turretRing: return [ring]
        case .turretBasket: return [basket]
        case .engine: return engine
        case .gearbox: return [clutch,gearbox]
        case .steering: return [steering]
        case .finalDrive: return [finalDrive]
        default: return []
        }
    }
    /// Every parameter once, for checks and lookups.
    public static var all: [Parameter] {
        var seen = Set<String>(), result: [Parameter] = []
        for c in Component.allCases { for g in groups(for:c) { for p in g.parameters where seen.insert(p.id).inserted { result.append(p) } } }
        return result
    }

    static let runningGear = [
        ParameterGroup(title:"Suspension",parameters:[
            .choice("gear.suspension","Suspension type",\.runningGear.suspension,help:"How each road wheel is sprung. Interleaved torsion bars let wheels overlap."),
            .number("gear.travel","Wheel travel",\.runningGear.suspensionTravel,0.08...0.6,step:0.01,unit:"mm",scale:1000,help:"Vertical movement available to each road wheel."),
        ]),
        ParameterGroup(title:"Wheels",parameters:[
            .count("gear.wheels","Road wheels",\.runningGear.roadWheels,3...12,unit:"per side",help:"Load-carrying wheels on each side."),
            .number("gear.diameter","Wheel diameter",\.runningGear.wheelDiameter,0.25...1.6,step:0.005,unit:"mm",scale:1000,help:"Outside diameter of each road wheel, including the tyre."),
            .count("gear.rollers","Return rollers",\.runningGear.returnRollers,0...6,unit:"per side",help:"Rollers carrying the upper track run. None for large Christie wheels."),
            .choice("gear.sprocket","Drive sprocket",\.runningGear.sprocket,help:"Which end of the track is driven. The idler goes at the other end."),
        ]),
        ParameterGroup(title:"Track",parameters:[
            .number("gear.trackWidth","Track width",\.runningGear.trackWidth,0.25...0.9,step:0.005,unit:"mm",scale:1000,help:"Width of each track shoe."),
            .number("gear.contact","Ground contact length",\.runningGear.contactLength,2...7.5,step:0.05,unit:"m",decimals:2,help:"Length of track on flat ground, from first to last road wheel."),
            .number("gear.offset","Track clearance",\.runningGear.trackClearance,0.025...0.6,step:0.005,unit:"mm",scale:1000,help:"Gap between the tub and the inner track edge."),
            .number("gear.pitch","Link pitch",\.runningGear.linkPitch,0.08...0.25,step:0.005,unit:"mm",scale:1000,help:"Length of one track link, pin to pin."),
        ]),
    ]

    static let dimensions = ParameterGroup(title:"Vehicle dimensions",parameters:[
        .number("hull.length","Hull length",\.hull.length,3...10,step:0.05,unit:"m",decimals:2,help:"Overall hull length, nose to tail."),
        .number("hull.width","Hull width",\.tubWidth,1.0...4.8,step:0.02,unit:"m",decimals:2,help:"Width across the widest part of the tub, measured below the shelves."),
        .number("hull.height","Hull height",\.hull.height,0.8...2.2,step:0.02,unit:"m",decimals:2,help:"Height of the hull body from floor to roof."),
        .number("hull.clearance","Ground clearance",\.hull.groundClearance,0.2...0.7,step:0.01,unit:"mm",scale:1000,help:"Gap between the floor plate and level ground."),
    ])

    static func plate(_ part: HullPart) -> ParameterGroup {
        let key = "hull.\(part.rawValue)", path = \VehicleDesign.hull[part]
        var rows: [Parameter] = [
            .number(key+".thickness","Thickness",path.appending(path:\.thickness),5...250,step:1,unit:"mm",help:"Plate thickness measured square to the face."),
        ]
        if part.isAngled {
            rows.append(.number(key+".angle","Angle",path.appending(path:\.angle),0...80,step:1,unit:"°",help:"Slope from vertical. Steeper plates present more steel along a level shot."))
        }
        rows.append(.choice(key+".material","Material",path.appending(path:\.material),help:"Cast steel is easier to shape; face-hardened plate shatters uncapped shot but cracks."))
        return ParameterGroup(title:part.title+" plate",parameters:rows)
    }

    static let sponsons = [ParameterGroup(title:"Track shelves",parameters:[
        .number("sponson.overhang","Overhang",\.sponsonOverhang,0...1.4,step:0.01,unit:"m",decimals:2,help:"Width of each structural extension above the tracks."),
        .number("sponson.height","Shelf height",\.shelfHeight,0.16...1.87,step:0.001,unit:"m",decimals:3,help:"Height of the shelf above the tub floor.")
            .within { ($0.hull.height*0.20)...($0.hull.height*0.85) },
    ])]

    static let ring = ParameterGroup(title:"Turret ring",parameters:[
        .number("turret.ring","Ring diameter",\.turret.ring.diameter,0.9...2.6,step:0.01,unit:"mm",scale:1000,help:"Inside diameter of the race. Limits the turret and the gun it can carry."),
        .number("turret.lateral","Lateral offset",\.turret.ring.lateral,-2...2,step:0.01,unit:"m",decimals:2,help:"Distance from the hull centreline."),
        .number("turret.position","Ring position",\.turret.ring.position,-3...3,step:0.05,unit:"m",decimals:2,help:"Distance forward of the hull's centre."),
        .choice("turret.traverse","Traverse drive",\.turret.ring.traverse,help:"What turns the turret. Hand cranks need no power but tire the gunner."),
        .number("turret.rate","Traverse rate",\.turret.ring.traverseRate,2...45,step:0.5,unit:"°/s",decimals:1,help:"Fastest powered traverse on level ground."),
    ])

    static let basket = ParameterGroup(title:"Turret basket",parameters:[
        .toggle("turret.floor","Rotating floor",\.turret.basket.rotatingFloor,help:"A floor that turns with the turret, so the crew need not step around the gun."),
        .number("turret.depth","Basket depth",\.turret.basket.depth,0.3...1.4,step:0.01,unit:"m",decimals:2,help:"How far the basket hangs below the ring."),
        .count("turret.crew","Turret crew",\.turret.basket.crew,1...4,help:"Crew stationed in the turret. One-man turrets slow every task."),
        .count("turret.rounds","Ready rounds",\.turret.basket.readyRounds,0...40,help:"Rounds stowed in the basket, within reach of the loader."),
    ])

    static let engine: [ParameterGroup] = {
        func e(_ d: VehicleDesign) -> Engine { d.powertrain.engine }
        let piston: (VehicleDesign) -> Bool = { e($0).isPiston }
        return [
        ParameterGroup(title:"Architecture",parameters:[
            .choice("engine.arrangement","Layout",\.powertrain.engine.arrangement,
                    help:"How the cylinders stand round the crank. A vee or flat is short for its cylinders; an inline is narrow; a radial is short and wide; an opposed-piston engine needs no heads; a gas turbine has no cylinders at all."),
            Parameter.count("engine.perBank","Cylinders per bank",\.powertrain.engine.perBank,1...9,
                   help:"More cylinders give more power from the same bore and stroke, and a longer, smoother engine.",when:piston)
                .within { d in let r = e(d).arrangement.perBank; return Double(r.lowerBound)...Double(r.upperBound) }
                .titled { d in
                    switch e(d).arrangement {
                    case .inline, .opposedPiston: return "Cylinders"
                    case .radial: return "Cylinders per row"
                    default: return "Cylinders per bank"
                    }
                }.hiddenWhenUnavailable,
            Parameter.count("engine.rows","Rows",\.powertrain.engine.rows,1...2,
                   help:"A second row behind the first doubles the cylinders on the same crankcase, but the rear row runs hotter.",
                   when:{ e($0).arrangement == .radial }).hiddenWhenUnavailable,
            Parameter.number("engine.bankAngle","Bank angle",\.powertrain.engine.bankAngle,30...135,step:1,unit:"°",
                    help:"Degrees between neighbouring banks. Some angles fire evenly and run smoothly; a wider vee is lower and broader.",
                    when:{ e($0).arrangement.bankAngles != nil })
                .within { d in e(d).arrangement.bankAngles ?? 30...135 }.hiddenWhenUnavailable,
            Parameter.number("engine.lean","Lean",\.powertrain.engine.lean,0...90,step:1,unit:"°",
                    help:"How far the block leans from upright. Laid flat, it fits under a low deck.",
                    when:{ e($0).arrangement.canLean }).hiddenWhenUnavailable,
            .toggle("engine.twin","Twin installation",\.powertrain.engine.twin,
                    help:"Two identical engines side by side, geared to one output. Twice the power from engines already in production, at the cost of width, weight and two of everything to maintain.",when:piston).hiddenWhenUnavailable,
            Parameter.choice("engine.cycle","Cycle",\.powertrain.engine.cycle,
                    help:"A two-stroke fires every turn: more power for its size, but it needs a blower to clear the cylinders and burns more fuel.",
                    when:{ e($0).isPiston && e($0).arrangement != .opposedPiston }).hiddenWhenUnavailable,
            Parameter.choice("engine.scavenging","Scavenging",\.powertrain.engine.scavenging,
                    help:"Loop scavenging needs only ports. Uniflow sweeps the air one way through the cylinder and out of exhaust valves in the head: it fills better, and gives each cylinder a unit injector.",
                    when:{ e($0).isTwoStroke && e($0).arrangement != .opposedPiston }).hiddenWhenUnavailable,
        ]),
        ParameterGroup(title:"Cylinders",parameters:[
            .number("engine.bore","Bore",\.powertrain.engine.bore,0.070...0.200,step:0.001,unit:"mm",scale:1000,
                    help:"Cylinder diameter. Wider bores swallow more air and fuel, and make the engine longer and wider.",when:piston).hiddenWhenUnavailable,
            .number("engine.stroke","Stroke",\.powertrain.engine.stroke,0.080...0.240,step:0.001,unit:"mm",scale:1000,
                    help:"Piston travel. A long stroke gives torque and height; at the same speed its pistons move faster.",when:piston).hiddenWhenUnavailable,
            Parameter.choice("engine.valvetrain","Valve gear",\.powertrain.engine.valvetrain,
                    help:"Side valves are low and simple but breathe poorly. Sleeves seal quietly at high compression. Pushrods keep the cam low; overhead cams let the engine rev; twin cams breathe best of all.",
                    when:{ d in e(d).isPiston && e(d).arrangement != .opposedPiston && !(e(d).isTwoStroke && e(d).scavenging == .loop) }).hiddenWhenUnavailable,
            Parameter.choice("engine.valves","Valves",\.powertrain.engine.valves,
                    help:"Four valves keep the cylinders breathing at high piston speed, at some cost in parts and friction.",
                    when:{ e($0).hasHeadValves }).hiddenWhenUnavailable,
            Parameter.choice("engine.cooling","Cooling",\.powertrain.engine.cooling,
                    help:"Air cooling needs no radiator, water or pumps to be holed, but its fans take power and the fins make the engine bigger.",
                    when:{ e($0).isPiston && e($0).arrangement != .radial }).hiddenWhenUnavailable,
            .choice("engine.block","Block",\.powertrain.engine.block,
                    help:"Aluminium saves several hundred kilograms but holds less cylinder pressure than cast iron.",when:piston).hiddenWhenUnavailable,
        ]),
        ParameterGroup(title:"Fuel and combustion",parameters:[
            .choice("engine.fuel","Fuel",\.powertrain.engine.fuel,
                    help:"Petrol engines are light and start easily, but burn and knock. Diesels sip fuel and need strong blocks. A multi-fuel diesel burns whatever the depot has, at high compression."),
            Parameter.number("engine.compression","Compression ratio",\.powertrain.engine.compression,4...24,step:0.1,unit:":1",decimals:1,
                    help:"Higher compression burns fuel more efficiently. A diesel needs it to start; a petrol engine knocks if the fuel's octane can't stand it.",when:piston)
                .within { d in e(d).fuel.compressionRange }.hiddenWhenUnavailable,
            Parameter.choice("engine.combustion","Injection",\.powertrain.engine.combustion,
                    help:"Direct injection is efficient and hard on parts. A pre-chamber is gentle and tolerant, but wastes heat and needs high compression to start.",
                    when:{ e($0).isPiston && !e($0).isSpark }).hiddenWhenUnavailable,
            Parameter.number("engine.fuelling","Full-load fuelling",\.powertrain.engine.fuelling,16...32,step:0.5,unit:":1 air",decimals:1,
                    help:"Air to fuel at full throttle. Richer settings give power until the fuel stops burning: then black smoke, heat and carbon.",
                    when:{ e($0).isPiston && !e($0).isSpark }).hiddenWhenUnavailable,
            Parameter.choice("engine.petrolFeed","Fuel feed",\.powertrain.engine.petrolFeed,
                    help:"Carburettors are simple and cheap. Injection meters each cylinder exactly, never ices, and keeps running upside down.",
                    when:{ e($0).isSpark }).hiddenWhenUnavailable,
            Parameter.number("engine.octane","Fuel octane",\.powertrain.engine.octane,50...100,step:1,unit:"",
                    help:"The fuel's resistance to knock. Low-grade pool petrol limits the compression and boost an engine can run before it must retard its timing.",
                    when:{ e($0).isSpark }).hiddenWhenUnavailable,
            Parameter.number("engine.mixture","Full-load mixture",\.powertrain.engine.mixture,10...16,step:0.1,unit:":1 air",decimals:1,
                    help:"Air to fuel at full throttle. A little rich gives the most power and keeps the valves cool; richer just wastes fuel.",
                    when:{ e($0).isSpark }).hiddenWhenUnavailable,
        ]),
        ParameterGroup(title:"Air supply",parameters:[
            .choice("engine.aspiration","Aspiration",\.powertrain.engine.aspiration,
                    help:"A geared supercharger costs power to drive but pulls from low speed. A turbo is free power once the exhaust spins it up.",when:piston).hiddenWhenUnavailable,
            .number("engine.boost","Boost",\.powertrain.engine.boost,0.2...2.5,step:0.05,unit:"bar",decimals:2,
                    help:"Charge pressure above the atmosphere at rated speed. More air, more fuel, more pressure and heat.",
                    when:{ e($0).isPiston && e($0).aspiration.isCharged }).hiddenWhenUnavailable,
        ]),
        ParameterGroup(title:"Gas turbine",parameters:[
            Parameter.number("engine.airflow","Airflow",\.powertrain.engine.airflow,1.5...10,step:0.1,unit:"kg/s",decimals:1,
                    help:"Air through the compressor each second. Power follows it, and so does the size of every part.",
                    when:{ !e($0).isPiston }).hiddenWhenUnavailable,
            Parameter.number("engine.pressureRatio","Pressure ratio",\.powertrain.engine.pressureRatio,4...20,step:0.5,unit:":1",decimals:1,
                    help:"How hard the compressor squeezes the air. Higher ratios are more efficient, up to a point, and need more stages.",
                    when:{ !e($0).isPiston }).hiddenWhenUnavailable,
            Parameter.number("engine.turbineTemperature","Turbine inlet",\.powertrain.engine.turbineTemperature,800...1300,step:10,unit:"°C",
                    help:"Gas temperature at the first turbine blades. Hotter gives power and economy, and shortens the blades' lives.",
                    when:{ !e($0).isPiston }).hiddenWhenUnavailable,
            Parameter.toggle("engine.recuperator","Recuperator",\.powertrain.engine.recuperator,
                    help:"A heat exchanger that warms the compressed air with the exhaust. It saves a great deal of fuel at part load and adds bulk and weight.",
                    when:{ !e($0).isPiston }).hiddenWhenUnavailable,
        ]),
        ParameterGroup(title:"Running",parameters:[
            .number("engine.rpm","Governed speed",\.powertrain.engine.ratedSpeed,1000...4500,step:50,unit:"rpm",
                    help:"Where the governor cuts the fuel; a gas turbine's output shaft speed. Faster gives power until the cylinders can no longer fill, and wears the pistons."),
        ]),
        ParameterGroup(title:"Placement",parameters:[
            .number("engine.position","Along the hull",\.powertrain.engine.position,-4...4,step:0.01,unit:"m",decimals:2,
                    help:"The engine's centre, forward of the hull's centre. Drag the engine on the floor in the cutaway to place it; it snaps to the floor's centroid."),
            .number("engine.lateral","Off the centreline",\.powertrain.engine.lateral,-1...1,step:0.01,unit:"m",decimals:2,
                    help:"Sideways offset. Dragging snaps it back to the centreline."),
        ]),
        ]
    }()

    static let clutch = ParameterGroup(title:"Clutch",parameters:[
        .choice("clutch.type","Type",\.powertrain.clutch.type,
                help:"Dry plates grip hardest for their size. Wet plates last but slip sooner. A fluid coupling or a converter needs no pedal and never stalls the engine, at a cost in power and weight; a converter also multiplies torque when pulling away."),
        .count("clutch.plates","Friction plates",\.powertrain.clutch.plates,1...6,
               help:"More plates carry more torque for the same springs, so the pedal can be lighter. Each one lengthens the bell.",
               when:{ $0.powertrain.clutch.isFriction }),
        .number("clutch.springs","Spring load",\.powertrain.clutch.springLoad,4...30,step:0.5,unit:"kN",decimals:1,
                help:"Clamp on the plates. Stronger springs carry more torque, and the driver's left leg holds every kilonewton of it off.",
                when:{ $0.powertrain.clutch.isFriction }),
    ])

    static let gearbox = ParameterGroup(title:"Gearbox",parameters:[
        .choice("gearbox.type","Type",\.powertrain.gearbox.type,
                help:"How a gear is engaged. Sliding mesh is cheap but slow to shift; constant mesh with dogs, like the original box, is quicker; synchromesh quicker still. Preselectors and automatics shift under load but waste power and weigh more."),
        .count("gearbox.forward","Forward gears",\.powertrain.gearbox.forwardGears,2...8,
               help:"More gears keep the engine near its best speed after each change, but every pair of gears adds a selector rail and lengthens the case."),
        .count("gearbox.reverse","Reverse",\.powertrain.gearbox.reverseGears,0...1,
               help:"A reverse gear runs through an idler between the shafts. Without one the tank cannot back out of trouble."),
        .number("gearbox.first","First gear",\.powertrain.gearbox.firstRatio,1.5...4,step:0.05,unit:":1",decimals:2,
                help:"Reduction in the lowest gear. Pinions have at least 12 teeth, so one pair can't go beyond 4 : 1; the final drive does the rest."),
        .number("gearbox.top","Top gear",\.powertrain.gearbox.topRatio,0.6...1.5,step:0.01,unit:":1",decimals:2,
                help:"Reduction in the highest gear. Below 1 is an overdrive: faster on roads, weaker on slopes."),
        .number("gearbox.module","Gear size",\.powertrain.gearbox.module,0.005...0.010,step:0.0005,unit:"mm",scale:1000,decimals:1,
                help:"Tooth module. Bigger teeth carry more torque before they break, but the whole box grows and gains weight with them."),
    ])

    static let steering = ParameterGroup(title:"Steering",parameters:[
        .choice("steering.type","Type",\.powertrain.steering.type,
                help:"Clutch-and-brake steers by slipping and braking one track and wastes power. Differentials keep both tracks driven; the double and triple kinds steer through gears from a wheel. Hydrostatic steering is stepless but heavy."),
        .toggle("steering.neutral","Neutral steer",\.powertrain.steering.neutralSteer,
                help:"Turning on the spot, one track forward and the other back. Only steering that drives both tracks through gears can do it."),
        .number("steering.radius","Geared turn radius",\.powertrain.steering.fixedRadius,1...40,step:0.5,unit:"m",decimals:1,
                help:"Radius of the efficient turn the steering is geared for. Tighter or wider turns slip the brakes.",
                when:{ $0.powertrain.steering.hasGearedRadius }),
        .number("steering.drum","Brake drums",\.powertrain.steering.brakeDrum,0.25...0.6,step:0.005,unit:"mm",scale:1000,
                help:"Diameter of the steering brake drums. Bigger drums make the controls lighter and shed heat better, but widen the units on the cross shaft.",
                when:{ $0.powertrain.steering.usesBrakes }),
    ])

    static let finalDrive = ParameterGroup(title:"Final drive",parameters:[
        .choice("final.type","Type",\.powertrain.finalDrive.type,help:"The last reduction between the steering unit and the sprocket."),
        .number("final.ratio","Final drive ratio",\.powertrain.finalDrive.ratio,2...15,step:0.05,unit:":1",decimals:2,help:"Reduction at the sprocket."),
        .count("final.teeth","Sprocket teeth",\.powertrain.finalDrive.sprocketTeeth,8...24,help:"Teeth on each drive sprocket."),
        .number("final.diameter","Sprocket diameter",\.powertrain.finalDrive.sprocketDiameter,0.35...1,step:0.005,unit:"mm",scale:1000,help:"Pitch diameter of the drive sprocket."),
    ])
}
