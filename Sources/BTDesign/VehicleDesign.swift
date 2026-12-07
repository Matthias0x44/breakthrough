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
    public var sponsons = Sponsons()
    public var turret = Turret()
    public var additionalTurrets: [Turret] = []
    public var powertrain = Powertrain()
    public init(name: String = "Untitled design") { self.name = name }

    enum CodingKeys: String, CodingKey { case name, description, hull, runningGear, sponsons, turret, additionalTurrets, powertrain }
    /// Designs saved before descriptions existed have none, so a missing description reads as empty.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        name = try c.decode(String.self,forKey:.name)
        description = try c.decodeIfPresent(String.self,forKey:.description) ?? ""
        hull = try c.decode(Hull.self,forKey:.hull)
        runningGear = try c.decode(RunningGear.self,forKey:.runningGear)
        sponsons = try c.decode(Sponsons.self,forKey:.sponsons)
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
    public var length = 6.4, width = 2.9, height = 1.3, groundClearance = 0.43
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
    /// Distance from the vehicle centreline to each track's centreline.
    public var trackOffset = 1.18
    public var linkPitch = 0.15
    public init() {}
}

// MARK: Sponsons

public enum SponsonSides: String, Codable, CaseIterable, Titled {
    case both, left, right
    public var title: String { ["Both sides","Left only","Right only"][Self.allCases.firstIndex(of:self)!] }
    public var count: Int { self == .both ? 2 : 1 }
}

public enum SponsonArmament: String, Codable, CaseIterable, Titled {
    case machineGun, lightGun, shortHowitzer, flameProjector
    public var title: String { ["Machine gun","Light gun","Short howitzer","Flame projector"][Self.allCases.firstIndex(of:self)!] }
}

public struct Sponsons: Codable, Equatable {
    public var enabled = false
    public var sides = SponsonSides.both
    public var length = 1.4, height = 0.8, protrusion = 0.55
    /// Distance forward of the hull's centre.
    public var position = 0.6
    public var armour = 20.0
    public var armament = SponsonArmament.machineGun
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
    public var depth = 0.85
    public var crew = 3
    public var readyRounds = 12
    public init() {}
}

public struct TurretShell: Codable, Equatable {
    public var form: BodyForm?
    public var name = "Medium turret"
    public var height = 0.72
    public var bustle = 0.28
    public init() {}
}

public struct Turret: Codable, Equatable {
    public var shell: TurretShell?
    public var ring = TurretRing(), basket = TurretBasket()
    public init() {}
}

// MARK: Powertrain

public enum Fuel: String, Codable, CaseIterable, Titled {
    case petrol, diesel, multifuel
    public var title: String { ["Petrol","Diesel","Multi-fuel"][Self.allCases.firstIndex(of:self)!] }
}

public enum CylinderLayout: String, Codable, CaseIterable, Titled {
    case inline, vee, opposed, radial
    public var title: String { ["Inline","Vee","Horizontally opposed","Radial"][Self.allCases.firstIndex(of:self)!] }
}

public enum Cooling: String, Codable, CaseIterable, Titled {
    case liquid, air
    public var title: String { self == .liquid ? "Liquid" : "Air" }
}

public enum EnginePosition: String, Codable, CaseIterable, Titled {
    case rear, middle, front
    public var title: String { ["Rear","Middle","Front"][Self.allCases.firstIndex(of:self)!] }
}

public struct Engine: Codable, Equatable {
    public var fuel = Fuel.petrol, layout = CylinderLayout.vee
    public var cylinders = 12
    /// Litres.
    public var displacement = 18.0
    public var power = 500.0, ratedSpeed = 2600.0
    public var cooling = Cooling.liquid, position = EnginePosition.rear
    public init() {}
}

public enum ClutchType: String, Codable, CaseIterable, Titled {
    case dryMultiPlate, wetMultiPlate, fluidCoupling, torqueConverter
    public var title: String { ["Dry multi-plate","Wet multi-plate","Fluid coupling","Torque converter"][Self.allCases.firstIndex(of:self)!] }
}

public struct Clutch: Codable, Equatable {
    public var type = ClutchType.dryMultiPlate
    /// Newton metres the clutch transmits before slipping.
    public var torqueCapacity = 2200.0
    public init() {}
}

public enum GearboxType: String, Codable, CaseIterable, Titled {
    case slidingMesh, constantMesh, synchromesh, preselector, automatic
    public var title: String { ["Sliding mesh","Constant mesh","Synchromesh","Preselector","Automatic"][Self.allCases.firstIndex(of:self)!] }
}

public struct Gearbox: Codable, Equatable {
    public var type = GearboxType.synchromesh
    public var forwardGears = 5, reverseGears = 1
    public var firstRatio = 6.5, topRatio = 0.85
    public init() {}
}

public enum SteeringType: String, Codable, CaseIterable, Titled {
    case clutchAndBrake, controlledDifferential, doubleDifferential, tripleDifferential, hydrostatic
    public var title: String {
        ["Clutch and brake","Controlled differential","Double differential","Triple differential","Hydrostatic"][Self.allCases.firstIndex(of:self)!]
    }
}

public struct Steering: Codable, Equatable {
    public var type = SteeringType.controlledDifferential
    public var neutralSteer = false
    /// Radius of the geared turn, in metres.
    public var fixedRadius = 9.0
    public init() {}
}

public enum FinalDriveType: String, Codable, CaseIterable, Titled {
    case spur, epicyclic, chain
    public var title: String { ["Spur reduction","Epicyclic","Chain"][Self.allCases.firstIndex(of:self)!] }
}

public struct FinalDrive: Codable, Equatable {
    public var type = FinalDriveType.spur
    public var ratio = 8.0
    public var sprocketTeeth = 13
    public var sprocketDiameter = 0.66
    public init() {}
}

public struct Powertrain: Codable, Equatable {
    public var engine = Engine(), clutch = Clutch(), gearbox = Gearbox(), steering = Steering(), finalDrive = FinalDrive()
    public init() {}
}
