import Foundation

/// Anything the design tools show by name.
public protocol Titled { var title: String { get } }

// MARK: - The design document

/// Everything a player has decided about one vehicle. Lengths are metres, armour millimetres,
/// angles degrees from vertical, power horsepower. Saved as JSON by `DesignArchive`.
public struct VehicleDesign: Codable, Equatable {
    public var name: String
    /// Free text from the designer: the vehicle's role, era, notes.
    public var description = ""
    public var hull = Hull()
    public var runningGear = RunningGear()
    public var hasPrimaryMount = false
    public var turret = Turret()
    public var additionalTurrets: [Turret] = []
    public var powertrain = Powertrain()
    public init(name: String = "Untitled design") { self.name = name }

    private enum LegacyGearKey: CodingKey { case trackOffset }
    enum CodingKeys: String, CodingKey { case name, description, hull, runningGear, hasPrimaryMount, turret, additionalTurrets, powertrain }
    /// Designs saved before descriptions existed have none, so a missing description reads as empty.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        name = try c.decode(String.self,forKey:.name)
        description = try c.decodeIfPresent(String.self,forKey:.description) ?? ""
        hull = try c.decode(Hull.self,forKey:.hull)
        if let grid=hull.form?.grid, grid.sides != 4 || grid.rows.last != 3 {
            throw DecodingError.dataCorruptedError(forKey:.hull,in:c,debugDescription:"Invalid hull sections")
        }
        runningGear = try c.decode(RunningGear.self,forKey:.runningGear)
        hasPrimaryMount = try c.decodeIfPresent(Bool.self,forKey:.hasPrimaryMount) ?? true
        // Earlier documents measured the entire shelf and pinned the tub to the track gauge.
        if hull.overhang == nil {
            let oldGear=try c.nestedContainer(keyedBy:LegacyGearKey.self,forKey:.runningGear)
            let offset=try oldGear.decode(Double.self,forKey:.trackOffset)
            let originalWidth=hull.width
            let half = max(0.26,min(hull.width*0.40,offset-runningGear.trackWidth/2-0.035))
            let shoulder=half*(hull.form?.innerBeltWidth ?? 1)
            hull.overhang=max(0,originalWidth/2*(hull.form?.belt.width ?? 1)-shoulder)
            hull.width = 2*half
            if var f=hull.form {
                f.belt.width=1;f.crown.width *= originalWidth/hull.upperWidth;hull.form=f
            }
            runningGear.trackClearance = max(0.025,offset-max(half*(hull.form?.innerBeltWidth ?? 1),half*0.88*(hull.form?.foot.width ?? 1))-runningGear.trackWidth/2)
        }
        turret = try c.decode(Turret.self,forKey:.turret)
        additionalTurrets = try c.decodeIfPresent([Turret].self,forKey:.additionalTurrets) ?? []
        powertrain = try c.decode(Powertrain.self,forKey:.powertrain)
    }
}

// MARK: Hull

public enum ArmourMaterial: String, Codable, CaseIterable, Titled {
    case rolled, cast, faceHardened
    public var title: String { ["Rolled homogeneous","Cast steel","Face-hardened"][Self.allCases.firstIndex(of:self)!] }
}

public struct Plate: Codable, Equatable {
    public var thickness: Double, angle: Double, material: ArmourMaterial
    public init(_ thickness: Double,_ angle: Double,_ material: ArmourMaterial = .rolled) {
        self.thickness = thickness; self.angle = angle; self.material = material
    }
}

public enum HullPart: String, Codable, CaseIterable, Titled {
    case upperGlacis, lowerGlacis, sides, roof, rear, floor
    public var title: String { ["Upper glacis","Lower glacis","Sides","Roof","Rear","Floor"][Self.allCases.firstIndex(of:self)!] }
    /// Roof and floor lie flat; every other plate is set at an angle from vertical.
    public var isAngled: Bool { self != .roof && self != .floor }
}

public struct Hull: Codable, Equatable {
    public var form: BodyForm?
    public var overhang: Double? = 0.58
    public var upperWidth: Double { width*(form?.innerBeltWidth ?? 1) + 2*(overhang ?? 0) }
    public var length = 6.4, width = 1.74, height = 1.3, groundClearance = 0.43
    public var upperGlacis = Plate(45,60), lowerGlacis = Plate(40,45), sides = Plate(30,0)
    public var roof = Plate(15,0), rear = Plate(25,10), floor = Plate(12,0)
    public init() {}
    public subscript(part: HullPart) -> Plate {
        get {
            switch part {
            case .upperGlacis: return upperGlacis
            case .lowerGlacis: return lowerGlacis
            case .sides: return sides
            case .roof: return roof
            case .rear: return rear
            case .floor: return floor
            }
        }
        set {
            switch part {
            case .upperGlacis: upperGlacis = newValue
            case .lowerGlacis: lowerGlacis = newValue
            case .sides: sides = newValue
            case .roof: roof = newValue
            case .rear: rear = newValue
            case .floor: floor = newValue
            }
        }
    }
}

// MARK: Running gear

public enum Suspension: String, Codable, CaseIterable, Titled {
    case leafSpringBogie, verticalVolute, horizontalVolute, christie, torsionBar, interleavedTorsionBar, horstmann, hydropneumatic
    public var title: String {
        ["Leaf-spring bogie","Vertical volute","Horizontal volute","Christie","Torsion bar","Interleaved torsion bar","Horstmann","Hydropneumatic"][Self.allCases.firstIndex(of:self)!]
    }
    /// Interleaved wheels may overlap one another; every other layout needs clear space between them.
    public var allowsOverlap: Bool { self == .interleavedTorsionBar }
}

public enum SprocketPosition: String, Codable, CaseIterable, Titled {
    case front, rear
    public var title: String { self == .front ? "Front drive" : "Rear drive" }
}

public struct RunningGear: Codable, Equatable {
    public var suspension = Suspension.torsionBar
    public var suspensionTravel = 0.30
    public var roadWheels = 6, returnRollers = 3
    public var wheelDiameter = 0.75
    public var sprocket = SprocketPosition.front
    public var trackWidth = 0.55, contactLength = 4.1
    /// Distance between the widest tub station and the inside of each shoe.
    public var sideClearance: Double? = 0.035
    public var trackClearance: Double {
        get {sideClearance ?? 0.035}
        set {sideClearance=newValue}
    }
    public var linkPitch = 0.15
    public init() {}
}

// MARK: Turret

public enum TraverseDrive: String, Codable, CaseIterable, Titled {
    case hand, hydraulic, electric, electroHydraulic
    public var title: String { ["Hand crank","Hydraulic","Electric","Electro-hydraulic"][Self.allCases.firstIndex(of:self)!] }
}

public struct TurretRing: Codable, Equatable {
    public var diameter = 1.75
    /// Distance forward of the hull's centre.
    public var position = 0.0
    public var lateral = 0.0
    public var traverse = TraverseDrive.hydraulic
    public var traverseRate = 20.0
    enum CodingKeys: String, CodingKey { case diameter, position, lateral, traverse, traverseRate }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        diameter = try c.decode(Double.self,forKey:.diameter)
        position = try c.decode(Double.self,forKey:.position)
        lateral = try c.decodeIfPresent(Double.self,forKey:.lateral) ?? 0
        traverse = try c.decode(TraverseDrive.self,forKey:.traverse)
        traverseRate = try c.decode(Double.self,forKey:.traverseRate)
    }
    public init() {}
}

public struct TurretBasket: Codable, Equatable {
    public var rotatingFloor = true
    public var depth = 0.75
    public var crew = 3
    public var readyRounds = 12
    public init() {}
}

public struct TurretShell: Codable, Equatable {
    public var form: BodyForm?
    /// Missing in saved turrets built with the original two-tier octagonal shell.
    public var straightSides: Bool? = true
    public var name = "Turret"
    public var height = 0.72
    public var bustle = 0.28
    public init() {}
    enum CodingKeys: CodingKey {case straightSides,form,name,height,bustle}
    public init(from decoder:Decoder) throws {
        let c=try decoder.container(keyedBy:CodingKeys.self)
        straightSides=try c.decodeIfPresent(Bool.self,forKey:.straightSides)
        form=try c.decodeIfPresent(BodyForm.self,forKey:.form)
        name=try c.decode(String.self,forKey:.name)
        height=try c.decode(Double.self,forKey:.height)
        bustle=try c.decode(Double.self,forKey:.bustle)
        if let grid=form?.grid, grid.sides != (straightSides == true ? 4:8) || grid.rows.last != (straightSides == true ? 1:2) {
            throw DecodingError.dataCorruptedError(forKey:.form,in:c,debugDescription:"Invalid turret sections")
        }
    }
}

public struct Turret: Codable, Equatable {
    public var shell: TurretShell?
    public var ring = TurretRing(), basket = TurretBasket()
    public init() {}
}

// MARK: Powertrain

// The engine is in EngineDesign.swift and the files beside it; the clutch, gearbox, steering and final drives are in Drivetrain.swift.

public enum ClutchType: String, Codable, CaseIterable, Titled {
    case dryMultiPlate, wetMultiPlate, fluidCoupling, torqueConverter
    public var title: String { ["Dry multi-plate","Wet multi-plate","Fluid coupling","Torque converter"][Self.allCases.firstIndex(of:self)!] }
}

public enum GearboxType: String, Codable, CaseIterable, Titled {
    case slidingMesh, constantMesh, synchromesh, preselector, automatic
    public var title: String { ["Sliding mesh","Constant mesh","Synchromesh","Preselector","Automatic"][Self.allCases.firstIndex(of:self)!] }
}

public enum SteeringType: String, Codable, CaseIterable, Titled {
    case clutchAndBrake, controlledDifferential, doubleDifferential, tripleDifferential, hydrostatic
    public var title: String {
        ["Clutch and brake","Controlled differential","Double differential","Triple differential","Hydrostatic"][Self.allCases.firstIndex(of:self)!]
    }
}

public enum FinalDriveType: String, Codable, CaseIterable, Titled {
    case spur, epicyclic, chain
    public var title: String { ["Spur reduction","Epicyclic","Chain"][Self.allCases.firstIndex(of:self)!] }
}

public struct Powertrain: Codable, Equatable {
    public var shaftRouting:ShaftRouting?
    /// Every edit leaves the engine inside what its arrangement and fuel allow.
    public var engine = Engine() { didSet { engine.normalise() } }
    public var clutch = Clutch(), gearbox = Gearbox(), steering = Steering(), finalDrive = FinalDrive()
    /// Parts of the train placed in the hull. A new design starts with none: the settings above are what each part will be
    /// when it is fitted.
    public var fitted: Set<Component> = []
    /// Shafts the player has run between fitted parts. A new design starts with none, so nothing drives anything.
    public var shafts: Set<ShaftLink> = []
    public init() {}

    /// Every part fitted and every shaft run.
    public static var complete: Powertrain {
        var p = Powertrain(); p.fitted = Set(Component.train); p.shafts = Set(ShaftLink.allCases); return p
    }
    public func isFitted(_ c: Component) -> Bool { fitted.contains(c) }
    /// Both ends of a shaft are fitted, so one can be run between them.
    public func canConnect(_ link: ShaftLink) -> Bool { fitted.contains(link.from) && fitted.contains(link.to) }
    /// A shaft counts only while both of its ends are fitted.
    public func isConnected(_ link: ShaftLink) -> Bool { shafts.contains(link) && canConnect(link) }
    public mutating func fit(_ c: Component) { fitted.insert(c) }
    /// Takes a part out, with the shafts to it and their routes: a new shaft starts straight.
    public mutating func remove(_ c: Component) {
        fitted.remove(c)
        for link in shafts where link.from == c || link.to == c { disconnect(link) }
    }
    public mutating func connect(_ link: ShaftLink) { if canConnect(link) { shafts.insert(link) } }
    public mutating func disconnect(_ link: ShaftLink) {
        shafts.remove(link)
        guard var routing = shaftRouting else { return }
        routing[link] = []
        shaftRouting = routing == ShaftRouting() ? nil : routing
    }
    /// The first gap between the engine and the sprockets, or nil when the engine drives them. The steering units bolt onto
    /// the gearbox's cross shaft and the final drives onto the hull sides at the sprockets; every other joint is a shaft.
    public var driveGap: String? {
        for c in Component.train where !fitted.contains(c) { return "No \(c.title.lowercased()) fitted." }
        for link in ShaftLink.allCases where !shafts.contains(link) { return "No shaft from the \(link.fromTitle) to the \(link.toTitle)." }
        return nil
    }

    enum CodingKeys: String, CodingKey { case shaftRouting, engine, clutch, gearbox, steering, finalDrive, fitted, shafts }
    /// Designs saved before parts could be left out had the whole train fitted and joined, so they open that way.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        shaftRouting = try c.decodeIfPresent(ShaftRouting.self,forKey:.shaftRouting)
        engine = try c.decodeIfPresent(Engine.self,forKey:.engine) ?? Engine()
        clutch = try c.decodeIfPresent(Clutch.self,forKey:.clutch) ?? Clutch()
        gearbox = try c.decodeIfPresent(Gearbox.self,forKey:.gearbox) ?? Gearbox()
        steering = try c.decodeIfPresent(Steering.self,forKey:.steering) ?? Steering()
        finalDrive = try c.decodeIfPresent(FinalDrive.self,forKey:.finalDrive) ?? FinalDrive()
        fitted = Set(try c.decodeIfPresent([Component].self,forKey:.fitted) ?? Component.train).intersection(Component.train)
        shafts = Set(try c.decodeIfPresent([ShaftLink].self,forKey:.shafts) ?? ShaftLink.allCases)
    }
    /// Sets are written in a fixed order, so saving the same design twice gives the same file.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy:CodingKeys.self)
        try c.encodeIfPresent(shaftRouting,forKey:.shaftRouting)
        try c.encode(engine,forKey:.engine); try c.encode(clutch,forKey:.clutch); try c.encode(gearbox,forKey:.gearbox)
        try c.encode(steering,forKey:.steering); try c.encode(finalDrive,forKey:.finalDrive)
        try c.encode(Component.train.filter(fitted.contains),forKey:.fitted)
        try c.encode(ShaftLink.allCases.filter(shafts.contains),forKey:.shafts)
    }
}

public extension VehicleDesign {
    /// The starting design with the whole train fitted and joined up.
    static var complete: VehicleDesign { var d = VehicleDesign(); d.powertrain = .complete; return d }
}
