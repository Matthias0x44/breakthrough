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
    case engine, clutch, gearbox, steering, finalDrive

    public var area: DesignArea {
        switch self {
        case .runningGear: return .runningGear
        case .upperGlacis, .lowerGlacis, .sides, .roof, .rear, .floor: return .hull
        case .sponsons: return .sponsons
        case .turretRing, .turretBasket: return .turret
        case .engine, .clutch, .gearbox, .steering, .finalDrive: return .powertrain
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
        case .clutch: return "Clutch"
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
    public let range: ClosedRange<Double>, step: Double
    /// Shown value = stored value × scale, e.g. metres stored and millimetres shown.
    public let unit: String, scale: Double, decimals: Int
    public let options: [String]
    private let read: (VehicleDesign) -> Double
    private let write: (inout VehicleDesign, Double) -> Void
    private let available: (VehicleDesign) -> Bool

    public func value(in design: VehicleDesign) -> Double { read(design) }
    public func isAvailable(in design: VehicleDesign) -> Bool { available(design) }
    public func set(_ value: Double, in design: inout VehicleDesign) { write(&design,snapped(value)) }
    public func snapped(_ value: Double) -> Double {
        let v = min(max(value,range.lowerBound),range.upperBound)
        return min(max((v/step).rounded()*step,range.lowerBound),range.upperBound)
    }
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
        case .clutch: return [clutch]
        case .gearbox: return [gearbox]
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
            .number("gear.offset","Track offset",\.runningGear.trackOffset,0.7...1.9,step:0.01,unit:"m",decimals:2,help:"Distance from the centreline to the middle of each track."),
            .number("gear.pitch","Link pitch",\.runningGear.linkPitch,0.08...0.25,step:0.005,unit:"mm",scale:1000,help:"Length of one track link, pin to pin."),
        ]),
    ]

    static let dimensions = ParameterGroup(title:"Vehicle dimensions",parameters:[
        .number("hull.length","Hull length",\.hull.length,3...10,step:0.05,unit:"m",decimals:2,help:"Overall hull length, nose to tail."),
        .number("hull.width","Hull width",\.hull.width,1.6...3.8,step:0.02,unit:"m",decimals:2,help:"Width across the upper hull and its track shelves."),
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

    static let sponsons: [ParameterGroup] = {
        let fitted: (VehicleDesign) -> Bool = { $0.sponsons.enabled }
        return [
            ParameterGroup(title:"Fitting",parameters:[
                .toggle("sponson.enabled","Sponsons fitted",\.sponsons.enabled,help:"Gun housings built out from the hull sides."),
                .choice("sponson.sides","Sides",\.sponsons.sides,help:"Fit one sponson or a matched pair.",when:fitted),
                .choice("sponson.armament","Armament",\.sponsons.armament,help:"Weapon carried in each sponson.",when:fitted),
            ]),
            ParameterGroup(title:"Shape",parameters:[
                .number("sponson.length","Length",\.sponsons.length,0.6...3,step:0.05,unit:"m",decimals:2,help:"Fore-and-aft length of each sponson.",when:fitted),
                .number("sponson.height","Height",\.sponsons.height,0.4...1.4,step:0.02,unit:"m",decimals:2,help:"Height of each sponson.",when:fitted),
                .number("sponson.protrusion","Protrusion",\.sponsons.protrusion,0.3...1.2,step:0.01,unit:"m",decimals:2,help:"How far each sponson stands out from the hull side.",when:fitted),
                .number("sponson.position","Position",\.sponsons.position,-3...3,step:0.05,unit:"m",decimals:2,help:"Distance forward of the hull's centre.",when:fitted),
                .number("sponson.armour","Armour",\.sponsons.armour,5...80,step:1,unit:"mm",help:"Thickness of the sponson faces.",when:fitted),
            ]),
        ]
    }()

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

    static let engine = [
        ParameterGroup(title:"Engine",parameters:[
            .choice("engine.fuel","Fuel",\.powertrain.engine.fuel,help:"Petrol is light and lively; diesel is economical and harder to ignite."),
            .choice("engine.layout","Cylinder layout",\.powertrain.engine.layout,help:"Arrangement of the cylinders. Sets the engine's length, height and width."),
            .count("engine.cylinders","Cylinders",\.powertrain.engine.cylinders,2...24,help:"Number of cylinders."),
            .number("engine.displacement","Displacement",\.powertrain.engine.displacement,2...40,step:0.1,unit:"L",decimals:1,help:"Total swept volume."),
        ]),
        ParameterGroup(title:"Output",parameters:[
            .number("engine.power","Rated power",\.powertrain.engine.power,40...1500,step:5,unit:"hp",help:"Gross power at the rated speed."),
            .number("engine.rpm","Rated speed",\.powertrain.engine.ratedSpeed,1200...4500,step:50,unit:"rpm",help:"Crankshaft speed at rated power."),
        ]),
        ParameterGroup(title:"Installation",parameters:[
            .choice("engine.cooling","Cooling",\.powertrain.engine.cooling,help:"Air cooling saves radiators and coolant; liquid cooling allows more power."),
            .choice("engine.position","Position",\.powertrain.engine.position,help:"Where the engine sits in the hull."),
        ]),
    ]

    static let clutch = ParameterGroup(title:"Clutch",parameters:[
        .choice("clutch.type","Type",\.powertrain.clutch.type,help:"Fluid couplings and converters take up drive smoothly at some cost in efficiency."),
        .number("clutch.capacity","Torque capacity",\.powertrain.clutch.torqueCapacity,200...6000,step:10,unit:"N·m",help:"Torque the clutch carries before it slips."),
    ])

    static let gearbox = ParameterGroup(title:"Gearbox",parameters:[
        .choice("gearbox.type","Type",\.powertrain.gearbox.type,help:"Sliding mesh is simple but needs double-declutching; preselectors and automatics shift under load."),
        .count("gearbox.forward","Forward gears",\.powertrain.gearbox.forwardGears,1...12,help:"Number of forward ratios."),
        .count("gearbox.reverse","Reverse gears",\.powertrain.gearbox.reverseGears,1...4,help:"Number of reverse ratios."),
        .number("gearbox.first","First gear ratio",\.powertrain.gearbox.firstRatio,2...12,step:0.05,unit:":1",decimals:2,help:"Reduction in the lowest gear."),
        .number("gearbox.top","Top gear ratio",\.powertrain.gearbox.topRatio,0.5...2,step:0.01,unit:":1",decimals:2,help:"Reduction in the highest gear. Below 1 is an overdrive."),
    ])

    static let steering = ParameterGroup(title:"Steering",parameters:[
        .choice("steering.type","Type",\.powertrain.steering.type,help:"Clutch-and-brake wastes power in turns; differentials keep both tracks driven."),
        .toggle("steering.neutral","Neutral steer",\.powertrain.steering.neutralSteer,help:"Turning on the spot, one track forward and the other back."),
        .number("steering.radius","Geared turn radius",\.powertrain.steering.fixedRadius,1...40,step:0.5,unit:"m",decimals:1,help:"Radius of the efficient turn the steering is geared for."),
    ])

    static let finalDrive = ParameterGroup(title:"Final drive",parameters:[
        .choice("final.type","Type",\.powertrain.finalDrive.type,help:"The last reduction between the steering unit and the sprocket."),
        .number("final.ratio","Final drive ratio",\.powertrain.finalDrive.ratio,2...15,step:0.05,unit:":1",decimals:2,help:"Reduction at the sprocket."),
        .count("final.teeth","Sprocket teeth",\.powertrain.finalDrive.sprocketTeeth,8...24,help:"Teeth on each drive sprocket."),
        .number("final.diameter","Sprocket diameter",\.powertrain.finalDrive.sprocketDiameter,0.35...1,step:0.005,unit:"mm",scale:1000,help:"Pitch diameter of the drive sprocket."),
    ])
}
