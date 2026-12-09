import Foundation

// The engine as the player designs it: any piston engine an armoured vehicle carried from the Great War to the Cold War,
// inline, vee, flat, broad-arrow, X, radial or opposed-piston, two- or four-stroke, petrol, diesel or multi-fuel, air- or
// liquid-cooled, alone or coupled to a twin, and the gas turbine that followed them. The stock engine is the V12 diesel
// ported from the original Breakthrough asset: a 60° four-stroke with one overhead camshaft per bank, 150 × 180 mm, 38.2 L.
// Its power, mass and manners are worked out from these choices (EnginePerformance.swift), and its shape is built from
// modular assets laid out to match them (EngineGeometry.swift, EngineAssets*.swift).

// MARK: - Choices

public enum EngineArrangement: String, Codable, CaseIterable, Titled {
    case inline, vee, flat, broadArrow, x, radial, opposedPiston, turbine
    public var title: String {
        ["Inline","Vee","Flat (boxer)","W (broad arrow)","X","Radial","Opposed piston","Gas turbine"][Self.allCases.firstIndex(of:self)!]
    }
    public var isPiston: Bool { self != .turbine }
    /// How many cylinders one bank, or one row of a radial, can hold.
    public var perBank: ClosedRange<Int> {
        switch self {
        case .inline: return 1...8
        case .vee: return 2...8
        case .flat: return 1...6
        case .broadArrow, .x: return 2...6
        case .radial: return 3...9
        case .opposedPiston: return 1...6
        case .turbine: return 0...0
        }
    }
    /// The angle between neighbouring banks, where the designer chooses it. X engines mirror it below the crank.
    public var bankAngles: ClosedRange<Double>? {
        switch self {
        case .vee: return 30...135
        case .broadArrow: return 30...75
        case .x: return 60...120
        default: return nil
        }
    }
    public var typicalPerBank: Int { [6,6,3,4,3,9,5,0][Self.allCases.firstIndex(of:self)!] }
    public var typicalAngle: Double { [0,60,180,60,90,0,0,0][Self.allCases.firstIndex(of:self)!] }
    /// Inline and opposed-piston engines can be leaned over, all the way to lying flat under a low deck.
    public var canLean: Bool { self == .inline || self == .opposedPiston }
}

public enum EngineCycle: String, Codable, CaseIterable, Titled {
    case fourStroke, twoStroke
    public var title: String { self == .fourStroke ? "Four-stroke" : "Two-stroke" }
}

/// How a two-stroke clears its cylinders: through ports at both ends of the stroke, or ports in and valves out.
public enum Scavenging: String, Codable, CaseIterable, Titled {
    case loop, uniflow
    public var title: String { self == .loop ? "Loop (ports only)" : "Uniflow (exhaust valves)" }
}

public enum Fuel: String, Codable, CaseIterable, Titled {
    case diesel, petrol, multifuel
    public var title: String { ["Diesel","Petrol","Multi-fuel"][Self.allCases.firstIndex(of:self)!] }
    /// Compression ratios the fuel can work with: petrol knocks above its band, diesel will not light below it.
    public var compressionRange: ClosedRange<Double> {
        switch self {
        case .petrol: return 4...10
        case .diesel: return 11...23
        case .multifuel: return 14...24
        }
    }
    public var typicalCompression: Double { [15,6.5,20][Self.allCases.firstIndex(of:self)!] }
    /// Kilograms a litre, for fuel use in litres.
    public var density: Double { [0.84,0.74,0.80][Self.allCases.firstIndex(of:self)!] }
    /// Joules a kilogram.
    public var heatingValue: Double { [42.8e6,43.5e6,42.5e6][Self.allCases.firstIndex(of:self)!] }
}

public enum PetrolFeed: String, Codable, CaseIterable, Titled {
    case carburettor, injection
    public var title: String { self == .carburettor ? "Carburettors" : "Fuel injection" }
}

public enum Valvetrain: String, Codable, CaseIterable, Titled {
    case sideValve, sleeve, pushrod, overheadCam, twinCam
    public var title: String {
        ["Side valves","Sleeve valves","Pushrods (OHV)","Overhead camshaft","Twin overhead cams"][Self.allCases.firstIndex(of:self)!]
    }
    /// Poppet valves in the head, where the number per cylinder is a choice.
    public var hasHeadValves: Bool { self == .pushrod || self == .overheadCam || self == .twinCam }
}

public enum ValveGear: String, Codable, CaseIterable, Titled {
    case two, four
    public var title: String { self == .two ? "2 per cylinder" : "4 per cylinder" }
}

public enum Combustion: String, Codable, CaseIterable, Titled {
    case prechamber, direct
    public var title: String { self == .prechamber ? "Pre-chamber" : "Direct injection" }
}

public enum Aspiration: String, Codable, CaseIterable, Titled {
    case natural, supercharged, turbocharged, intercooled
    public var title: String { ["Naturally aspirated","Supercharged","Turbocharged","Turbo, intercooled"][Self.allCases.firstIndex(of:self)!] }
    public var isCharged: Bool { self != .natural }
    public var isTurbo: Bool { self == .turbocharged || self == .intercooled }
}

public enum Cooling: String, Codable, CaseIterable, Titled {
    case liquid, air
    public var title: String { self == .liquid ? "Liquid" : "Air" }
}

public enum BlockMaterial: String, Codable, CaseIterable, Titled {
    case castIron, aluminium
    public var title: String { self == .castIron ? "Cast iron" : "Aluminium alloy" }
    /// Peak cylinder pressure the block, head studs and gaskets hold, in bar.
    public var pressureLimit: Double { self == .castIron ? 135 : 95 }
}

// MARK: - The engine as designed

/// Lengths in metres; `position` and `lateral` place the engine's centre on the hull floor, forward of the hull's centre and to
/// the side of its centreline. Choosing a new arrangement resets the choices that only make sense for the old one.
public struct Engine: Codable, Equatable, Hashable {
    public var arrangement = EngineArrangement.vee { didSet { if arrangement != oldValue { adopt(from:oldValue) } } }
    /// Cylinders in each bank; for a radial, in each row.
    public var perBank = 6
    /// Radials only: one row of cylinders or two.
    public var rows = 1
    /// Degrees between neighbouring banks: vee, broad-arrow and X engines.
    public var bankAngle = 60.0
    /// Degrees an inline or opposed-piston engine leans over from upright.
    public var lean = 0.0
    /// Two identical engines side by side, geared to one output.
    public var twin = false
    public var cycle = EngineCycle.fourStroke
    public var scavenging = Scavenging.uniflow
    public var bore = 0.150, stroke = 0.180
    public var valvetrain = Valvetrain.overheadCam
    public var valves = ValveGear.four
    public var cooling = Cooling.liquid
    public var block = BlockMaterial.aluminium
    /// A new fuel brings the compression ratio to what suits it.
    public var fuel = Fuel.diesel { didSet { if fuel != oldValue { compression = fuel.typicalCompression } } }
    public var compression = 15.0
    /// Diesel and multi-fuel: how the fuel goes in, and air to fuel by mass at full load (the pump's maximum-fuel stop).
    public var combustion = Combustion.direct
    public var fuelling = 22.0
    /// Petrol: the fuel's anti-knock rating, the carburettors' full-load air to fuel, and how the fuel is metered.
    public var octane = 74.0
    public var mixture = 12.5
    public var petrolFeed = PetrolFeed.carburettor
    public var aspiration = Aspiration.natural
    /// Charge pressure above the atmosphere at rated speed, in bar. Charged engines only.
    public var boost = 0.6
    /// Governed full-load speed of the output shaft.
    public var ratedSpeed = 2000.0
    /// Gas turbines: air through the compressor in kilograms a second, its pressure ratio, the gas temperature at the
    /// turbine inlet in °C, and whether a recuperator warms the compressed air with the exhaust.
    public var airflow = 5.0, pressureRatio = 12.0, turbineTemperature = 1150.0
    public var recuperator = true
    public var position = -1.75, lateral = 0.0
    public init() {}

    /// Leaves an arrangement: cylinder counts and angles start from what is typical of the new one, and what it forces is set.
    private mutating func adopt(from old: EngineArrangement) {
        perBank = arrangement.typicalPerBank
        rows = 1
        bankAngle = arrangement.typicalAngle
        lean = 0
        if arrangement == .radial { cooling = .air }
        if arrangement == .opposedPiston { cycle = .twoStroke } else if old == .opposedPiston { cycle = .fourStroke }
        if arrangement == .turbine { twin = false }
    }

    // MARK: What follows from the choices

    public var isPiston: Bool { arrangement.isPiston }
    public var isTwoStroke: Bool { isPiston && (cycle == .twoStroke || arrangement == .opposedPiston) }
    public var isSpark: Bool { isPiston && fuel == .petrol }
    /// Air-cooled, as every radial is.
    public var isAirCooled: Bool { isPiston && (cooling == .air || arrangement == .radial) }
    /// Engines coupled side by side: one, or two for a twin.
    public var units: Int { twin && isPiston ? 2 : 1 }
    /// Banks of cylinders round each crank; a radial's rows count as its banks.
    public var banks: Int {
        switch arrangement {
        case .inline, .opposedPiston: return 1
        case .vee, .flat: return 2
        case .broadArrow: return 3
        case .x: return 4
        case .radial: return rows
        case .turbine: return 0
        }
    }
    /// Cylinders in one engine of a twin, or in the engine.
    public var cylinders: Int { isPiston ? banks*perBank : 0 }
    public var totalCylinders: Int { cylinders*units }
    /// Opposed-piston cylinders hold two pistons, each sweeping its stroke.
    public var pistonsPerCylinder: Int { arrangement == .opposedPiston ? 2 : 1 }
    /// Swept volume in litres, both engines of a twin together.
    public var displacement: Double { Double(totalCylinders*pistonsPerCylinder) * .pi/4*bore*bore*stroke*1000 }
    /// Valves in the head: the choice applies to four-strokes and uniflow two-strokes with poppet valves.
    public var hasHeadValves: Bool {
        guard isPiston, arrangement != .opposedPiston else { return false }
        if isTwoStroke { return scavenging == .uniflow }
        return valvetrain.hasHeadValves
    }
    /// The valve gear actually fitted: a uniflow two-stroke's exhaust valves are worked like a four-stroke's, never by sleeves
    /// or from the side; a loop-scavenged two-stroke or an opposed-piston engine has only ports.
    public var effectiveValvetrain: Valvetrain? {
        guard isPiston, arrangement != .opposedPiston else { return nil }
        if isTwoStroke {
            guard scavenging == .uniflow else { return nil }
            return valvetrain.hasHeadValves ? valvetrain : .pushrod
        }
        return valvetrain
    }

    /// What the engine is called: "V12 diesel", "Twin inline 6 two-stroke diesel", "9-cylinder radial petrol".
    public var designation: String {
        guard isPiston else { return recuperator ? "Recuperated gas turbine" : "Gas turbine" }
        var layout: String
        switch arrangement {
        case .inline: layout = lean >= 60 ? "Horizontal \(perBank)" : "Inline \(perBank)"
        case .vee: layout = "V\(cylinders)"
        case .flat: layout = "Flat \(cylinders)"
        case .broadArrow: layout = "W\(cylinders)"
        case .x: layout = "X\(cylinders)"
        case .radial: layout = rows > 1 ? "\(cylinders)-cylinder twin-row radial" : "\(cylinders)-cylinder radial"
        case .opposedPiston: layout = "Opposed-piston \(perBank)"
        case .turbine: layout = ""
        }
        if isAirCooled && arrangement != .radial { layout = "Air-cooled "+layout.prefix(1).lowercased()+layout.dropFirst() }
        if twin { layout = "Twin "+layout.prefix(1).lowercased()+layout.dropFirst() }
        if isTwoStroke && arrangement != .opposedPiston { layout += " two-stroke" }
        // "Air-cooled V12" keeps its capital V; only words are lowered.
        layout = layout.replacingOccurrences(of:" v",with:" V").replacingOccurrences(of:" w",with:" W").replacingOccurrences(of:" x",with:" X")
        return layout+" "+(fuel == .multifuel ? "multi-fuel" : fuel.rawValue)
    }

    // MARK: Files

    enum CodingKeys: String, CodingKey {
        case arrangement, perBank, rows, bankAngle, lean, twin, cycle, scavenging, bore, stroke, valvetrain, valves, cooling, block
        case fuel, compression, combustion, fuelling, octane, mixture, petrolFeed, aspiration, boost, ratedSpeed
        case airflow, pressureRatio, turbineTemperature, recuperator, position, lateral
    }
    private enum LegacyKeys: String, CodingKey { case bank }
    /// Designs saved before the toolbox opened up were all the V12 diesel; whatever is missing takes the stock engine's
    /// value, and the old three-way bank choice becomes its angle.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self), stock = Engine()
        func read<T: Decodable>(_ key: CodingKeys,_ fallback: T) throws -> T { try c.decodeIfPresent(T.self,forKey:key) ?? fallback }
        arrangement = try read(.arrangement,stock.arrangement)
        perBank = try read(.perBank,stock.perBank)
        rows = min(2,max(1,try read(.rows,stock.rows)))
        if let angle = try c.decodeIfPresent(Double.self,forKey:.bankAngle) { bankAngle = angle }
        else {
            let legacy = try decoder.container(keyedBy:LegacyKeys.self)
            bankAngle = ["narrow":45,"even":60,"wide":90][try legacy.decodeIfPresent(String.self,forKey:.bank) ?? "even"] ?? 60
        }
        lean = try read(.lean,stock.lean)
        twin = try read(.twin,stock.twin)
        cycle = try read(.cycle,stock.cycle)
        scavenging = try read(.scavenging,stock.scavenging)
        bore = try read(.bore,stock.bore)
        stroke = try read(.stroke,stock.stroke)
        valvetrain = try read(.valvetrain,stock.valvetrain)
        valves = try read(.valves,stock.valves)
        cooling = try read(.cooling,stock.cooling)
        block = try read(.block,stock.block)
        fuel = try read(.fuel,stock.fuel)
        compression = try read(.compression,stock.compression)
        combustion = try read(.combustion,stock.combustion)
        fuelling = try read(.fuelling,stock.fuelling)
        octane = try read(.octane,stock.octane)
        mixture = try read(.mixture,stock.mixture)
        petrolFeed = try read(.petrolFeed,stock.petrolFeed)
        aspiration = try read(.aspiration,stock.aspiration)
        boost = try read(.boost,stock.boost)
        ratedSpeed = min(4500,max(1000,try read(.ratedSpeed,stock.ratedSpeed)))
        airflow = try read(.airflow,stock.airflow)
        pressureRatio = try read(.pressureRatio,stock.pressureRatio)
        turbineTemperature = try read(.turbineTemperature,stock.turbineTemperature)
        recuperator = try read(.recuperator,stock.recuperator)
        position = try read(.position,stock.position)
        lateral = try read(.lateral,stock.lateral)
        normalise()
    }

    /// Brings every choice inside what the arrangement and fuel allow, as the parameter controls do.
    public mutating func normalise() {
        let span = arrangement.perBank
        if isPiston { perBank = min(span.upperBound,max(span.lowerBound,perBank)) }
        if let angles = arrangement.bankAngles { bankAngle = min(angles.upperBound,max(angles.lowerBound,bankAngle)) }
        if arrangement == .radial { cooling = .air }
        if arrangement == .opposedPiston { cycle = .twoStroke }
        if !arrangement.canLean { lean = 0 }
        if !isPiston { twin = false }
        compression = min(fuel.compressionRange.upperBound,max(fuel.compressionRange.lowerBound,compression))
    }

    /// The engine with its placement cleared: everything its shape and output depend on.
    public var design: Engine { var e = self; e.position = 0; e.lateral = 0; return e }
}

// MARK: - Starting points

/// Typical engines of each kind and period, to start a design from. Applying one keeps the engine where it sits in the hull.
public enum EngineTemplate: String, CaseIterable, Titled {
    case greatWarSleeve, sideValveV8s, flatFour, wartimePetrolV12, aeroV12, radialNine, broadArrow, stockDiesel, twinTwoStroke
    case airCooledDiesel, verticalOpposed, horizontalOpposed, flatTwelve, multiFuelV10, twinTurboV12, simpleTurbine, recuperatedTurbine

    public var title: String {
        switch self {
        case .greatWarSleeve: return "Sleeve-valve inline 6 petrol"
        case .sideValveV8s: return "Twin side-valve V8 petrol"
        case .flatFour: return "Air-cooled flat 4 petrol"
        case .wartimePetrolV12: return "V12 petrol"
        case .aeroV12: return "Aero-derived V12 petrol"
        case .radialNine: return "9-cylinder radial petrol"
        case .broadArrow: return "Broad-arrow W12 petrol"
        case .stockDiesel: return "V12 diesel"
        case .twinTwoStroke: return "Twin inline 6 two-stroke diesel"
        case .airCooledDiesel: return "Air-cooled turbo V12 diesel"
        case .verticalOpposed: return "Opposed-piston 6 multi-fuel"
        case .horizontalOpposed: return "Horizontal opposed-piston 5 diesel"
        case .flatTwelve: return "Flat 12 multi-fuel"
        case .multiFuelV10: return "Supercharged V10 multi-fuel"
        case .twinTurboV12: return "Twin-turbo V12 diesel"
        case .simpleTurbine: return "Simple-cycle gas turbine"
        case .recuperatedTurbine: return "Recuperated gas turbine"
        }
    }
    public var era: String {
        switch self {
        case .greatWarSleeve: return "Great War"
        case .sideValveV8s, .flatFour, .broadArrow: return "Interwar"
        case .wartimePetrolV12, .aeroV12, .radialNine, .stockDiesel, .twinTwoStroke: return "Second World War"
        case .airCooledDiesel, .verticalOpposed, .flatTwelve, .multiFuelV10, .horizontalOpposed: return "Early Cold War"
        case .twinTurboV12, .simpleTurbine, .recuperatedTurbine: return "Late Cold War"
        }
    }

    /// The template's engine, standing where `placed` stands.
    public func engine(at placed: Engine = Engine()) -> Engine {
        var e = Engine()
        func piston(_ a: EngineArrangement,_ perBank: Int,bore: Double,stroke: Double,rpm: Double,_ fuel: Fuel,compression: Double) {
            e.arrangement = a; e.perBank = perBank; e.bore = bore; e.stroke = stroke; e.ratedSpeed = rpm
            e.fuel = fuel; e.compression = compression
        }
        switch self {
        case .greatWarSleeve:
            piston(.inline,6,bore:0.150,stroke:0.150,rpm:1000,.petrol,compression:4.4)
            e.valvetrain = .sleeve; e.valves = .two; e.block = .castIron; e.octane = 58; e.mixture = 12.8
        case .sideValveV8s:
            piston(.vee,4,bore:0.089,stroke:0.114,rpm:3400,.petrol,compression:7.0)
            e.bankAngle = 90; e.twin = true; e.valvetrain = .sideValve; e.valves = .two; e.block = .castIron; e.octane = 80
        case .flatFour:
            piston(.flat,2,bore:0.105,stroke:0.120,rpm:2800,.petrol,compression:6.0)
            e.cooling = .air; e.valvetrain = .pushrod; e.valves = .two; e.block = .aluminium; e.octane = 70
        case .wartimePetrolV12:
            piston(.vee,6,bore:0.105,stroke:0.115,rpm:3000,.petrol,compression:6.5)
            e.valvetrain = .overheadCam; e.valves = .two; e.block = .castIron; e.octane = 74
        case .aeroV12:
            piston(.vee,6,bore:0.137,stroke:0.152,rpm:2550,.petrol,compression:6.0)
            e.valvetrain = .overheadCam; e.valves = .four; e.block = .aluminium; e.octane = 70
        case .radialNine:
            piston(.radial,9,bore:0.127,stroke:0.140,rpm:2400,.petrol,compression:5.7)
            e.valvetrain = .pushrod; e.valves = .two; e.block = .aluminium; e.octane = 80; e.aspiration = .supercharged; e.boost = 0.5
        case .broadArrow:
            piston(.broadArrow,4,bore:0.140,stroke:0.130,rpm:2000,.petrol,compression:5.8)
            e.valvetrain = .twinCam; e.valves = .four; e.block = .aluminium; e.octane = 70
        case .stockDiesel:
            break
        case .twinTwoStroke:
            piston(.inline,6,bore:0.108,stroke:0.127,rpm:2100,.diesel,compression:17)
            e.twin = true; e.cycle = .twoStroke; e.scavenging = .uniflow; e.valvetrain = .pushrod; e.valves = .four
            e.block = .castIron; e.fuelling = 25
        case .airCooledDiesel:
            piston(.vee,6,bore:0.146,stroke:0.146,rpm:2400,.diesel,compression:16)
            e.bankAngle = 90; e.cooling = .air; e.valvetrain = .pushrod; e.valves = .four; e.block = .castIron
            e.aspiration = .turbocharged; e.boost = 1.1; e.fuelling = 24
        case .verticalOpposed:
            piston(.opposedPiston,6,bore:0.118,stroke:0.146,rpm:2100,.multifuel,compression:18)
            e.block = .castIron; e.aspiration = .supercharged; e.boost = 0.5; e.fuelling = 25
        case .horizontalOpposed:
            piston(.opposedPiston,5,bore:0.120,stroke:0.120,rpm:2800,.diesel,compression:15)
            e.lean = 90; e.block = .aluminium; e.aspiration = .intercooled; e.boost = 0.7; e.fuelling = 28
        case .flatTwelve:
            piston(.flat,6,bore:0.145,stroke:0.145,rpm:2600,.multifuel,compression:20)
            e.valvetrain = .overheadCam; e.valves = .four; e.block = .castIron; e.aspiration = .supercharged; e.boost = 0.8; e.fuelling = 23
        case .multiFuelV10:
            piston(.vee,5,bore:0.165,stroke:0.175,rpm:2200,.multifuel,compression:18)
            e.bankAngle = 90; e.valvetrain = .overheadCam; e.valves = .four; e.block = .castIron
            e.aspiration = .supercharged; e.boost = 0.9; e.fuelling = 23
        case .twinTurboV12:
            piston(.vee,6,bore:0.170,stroke:0.175,rpm:2500,.diesel,compression:13.5)
            e.bankAngle = 90; e.valvetrain = .twinCam; e.valves = .four; e.block = .castIron
            e.aspiration = .intercooled; e.boost = 1.5; e.fuelling = 25
        case .simpleTurbine:
            e.arrangement = .turbine; e.airflow = 3.9; e.pressureRatio = 9.4; e.turbineTemperature = 1050; e.recuperator = false; e.ratedSpeed = 3000
        case .recuperatedTurbine:
            e.arrangement = .turbine; e.airflow = 4.8; e.pressureRatio = 14.5; e.turbineTemperature = 1150; e.recuperator = true; e.ratedSpeed = 3000
        }
        e.normalise()
        e.position = placed.position; e.lateral = placed.lateral
        return e
    }
}
