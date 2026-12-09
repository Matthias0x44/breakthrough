import Foundation
import simd

// The power train behind the engine: clutch, gearbox, steering and final drives, and the driver's station the steering
// carries. The gearbox is ported from the original Breakthrough asset (Tools/Blender/Gearbox/build_gearbox.py in
// Breakthrough Swift): a two-shaft constant-mesh box whose tooth counts come from the ratios at one centre distance,
// with a bevel drive to a cross shaft. The steering units ride on that cross shaft, and a final drive on each side
// carries the drive down or across to its sprocket. Each part's performance follows from its parameters.

// MARK: - Clutch

public struct Clutch: Codable, Equatable {
    public var type = ClutchType.dryMultiPlate
    /// Friction plates in the pack. More plates carry more torque for the same spring load, and lengthen the bell.
    public var plates = 3
    /// Spring clamp on the pack, in kilonewtons. The driver's left foot holds it off through the pedal.
    public var springLoad = 12.0
    public init() {}
    private enum CodingKeys: String, CodingKey { case type, plates, springLoad }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self), stock = Clutch()
        type = try c.decodeIfPresent(ClutchType.self,forKey:.type) ?? stock.type
        plates = min(6,max(1,try c.decodeIfPresent(Int.self,forKey:.plates) ?? stock.plates))
        springLoad = min(30,max(4,try c.decodeIfPresent(Double.self,forKey:.springLoad) ?? stock.springLoad))
    }

    public var isFriction: Bool { type == .dryMultiPlate || type == .wetMultiPlate }
    /// Middle of the friction faces, in metres, and the pedal's leverage over the springs.
    static let meanRadius = 0.1325, pedalLeverage = 38.0
    /// Newton metres the pack carries before it slips. Couplings and converters slip by design and never lock solid.
    public var torqueCapacity: Double {
        switch type {
        case .dryMultiPlate: return 0.30*springLoad*1000*Self.meanRadius*2*Double(plates)
        case .wetMultiPlate: return 0.11*springLoad*1000*Self.meanRadius*2*Double(plates)
        case .fluidCoupling, .torqueConverter: return .infinity
        }
    }
    /// Kilograms-force on the clutch pedal to free the pack. Couplings and converters have no pedal.
    public var pedalForce: Double { isFriction ? springLoad*1000/Self.pedalLeverage/9.81 : 0 }
    /// Power passed at full load: a fluid coupling slips a little, a converter churns its oil.
    public var efficiency: Double { [1,1,0.97,0.88][ClutchType.allCases.firstIndex(of:type)!] }
    /// Output speed over input speed at full load.
    public var speedRatio: Double { [1,1,0.97,0.92][ClutchType.allCases.firstIndex(of:type)!] }
    /// A converter multiplies torque when the vehicle is held still.
    public var stallMultiplication: Double { type == .torqueConverter ? 2.1 : 1 }
    public var mass: Double {
        switch type {
        case .dryMultiPlate, .wetMultiPlate: return 38+9*Double(plates)+springLoad*1.2+(type == .wetMultiPlate ? 25 : 0)
        case .fluidCoupling: return 115
        case .torqueConverter: return 175
        }
    }
}

// MARK: - Gearbox

public struct Gearbox: Codable, Equatable {
    public var type = GearboxType.constantMesh
    public var forwardGears = 5, reverseGears = 1
    /// Target reductions in the lowest and highest gear. The gears between are spaced evenly in proportion.
    public var firstRatio = 3.6, topRatio = 0.78
    /// Tooth module in metres. Bigger teeth carry more torque, in a bigger and heavier box.
    public var module = 0.007
    public init() {}
    private enum CodingKeys: String, CodingKey { case type, forwardGears, reverseGears, firstRatio, topRatio, module }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self), stock = Gearbox()
        type = try c.decodeIfPresent(GearboxType.self,forKey:.type) ?? stock.type
        forwardGears = min(8,max(2,try c.decodeIfPresent(Int.self,forKey:.forwardGears) ?? stock.forwardGears))
        reverseGears = min(1,max(0,try c.decodeIfPresent(Int.self,forKey:.reverseGears) ?? stock.reverseGears))
        firstRatio = min(4,max(1.5,try c.decodeIfPresent(Double.self,forKey:.firstRatio) ?? stock.firstRatio))
        topRatio = min(1.5,max(0.6,try c.decodeIfPresent(Double.self,forKey:.topRatio) ?? stock.topRatio))
        module = min(0.010,max(0.005,try c.decodeIfPresent(Double.self,forKey:.module) ?? stock.module))
    }

    private var index: Int { GearboxType.allCases.firstIndex(of:type)! }
    /// Size relative to the original 7 mm box.
    public var scale: Double { module/0.007 }
    public var efficiency: Double { [0.965,0.965,0.96,0.94,0.90][index] }
    /// Seconds with the drive interrupted for each change: double-declutching a crash box, dogs, cones, a pre-selected band, a valve.
    public var shiftTime: Double { [2.4,1.6,1.0,0.5,0.3][index] }
    /// Newton metres at the input shaft before first-gear teeth start to break. Synchroniser cones take room from the gears.
    public var torqueCapacity: Double { 2800*scale*scale*(type == .synchromesh ? 0.92 : 1) }
    public func mass(rails: Int) -> Double { (180+55*Double(rails))*scale*scale*[0.95,1,1.08,1.25,1.4][index] }
}

/// Tooth counts from the ratios at one centre distance, as the original asset chose them: every pair has 60 teeth between
/// its two gears so all of them mesh at the same 0.21 m spacing (scaled with the module). Pinions have at least 12 teeth,
/// which caps any one pair at 4 : 1. Reverse runs through an idler, so its pair needs room left between the shafts.
public struct GearSet: Equatable {
    public struct Speed: Equatable {
        public let label: String, input: Int, output: Int
        public var ratio: Double { Double(output)/Double(input) }
    }
    public static let toothSum = 60, smallestPinion = 12
    public let forward: [Speed]
    public let reverse: Speed?
    /// Each selector rail carries one dog collar between two gears.
    public var rails: Int { (forward.count+(reverse == nil ? 0 : 1)+1)/2 }
    public var all: [Speed] { forward+(reverse.map { [$0] } ?? []) }

    public init(_ g: Gearbox) {
        let n = min(8,max(2,g.forwardGears))
        let first = min(4,max(1.5,g.firstRatio)), top = min(first,min(1.5,max(0.6,g.topRatio)))
        forward = (0..<n).map { i in
            let target = first*pow(top/first,Double(i)/Double(n-1))
            let pinion = max(Self.smallestPinion,min(Self.toothSum-Self.smallestPinion,Int((Double(Self.toothSum)/(1+target)).rounded())))
            return Speed(label:"\(i+1)",input:pinion,output:Self.toothSum-pinion)
        }
        guard g.reverseGears > 0 else { reverse = nil; return }
        var found: Speed?
        for pinion in [13,12] {
            let output = Int((Double(pinion)*first*0.8).rounded())
            if pinion+output <= Self.toothSum-6 { found = Speed(label:"R",input:pinion,output:output); break }
        }
        reverse = found ?? Speed(label:"R",input:12,output:Self.toothSum-18)
    }
}

// MARK: - Steering

public struct Steering: Codable, Equatable {
    public var type = SteeringType.controlledDifferential
    public var neutralSteer = false
    /// Radius of the geared turn, in metres.
    public var fixedRadius = 9.0
    /// Diameter of the steering brake drums. Bigger drums need less pull on the controls but widen the units.
    public var brakeDrum = 0.40
    public init() {}
    private enum CodingKeys: String, CodingKey { case type, neutralSteer, fixedRadius, brakeDrum }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self), stock = Steering()
        type = try c.decodeIfPresent(SteeringType.self,forKey:.type) ?? stock.type
        neutralSteer = try c.decodeIfPresent(Bool.self,forKey:.neutralSteer) ?? stock.neutralSteer
        fixedRadius = try c.decodeIfPresent(Double.self,forKey:.fixedRadius) ?? stock.fixedRadius
        brakeDrum = min(0.6,max(0.25,try c.decodeIfPresent(Double.self,forKey:.brakeDrum) ?? stock.brakeDrum))
    }

    private var index: Int { SteeringType.allCases.firstIndex(of:type)! }
    /// Differentials that steer through gears are worked with a wheel; brake steering with a pair of levers.
    public var usesWheel: Bool { type == .doubleDifferential || type == .tripleDifferential || type == .hydrostatic }
    public var canNeutralSteer: Bool { usesWheel }
    public var hasGearedRadius: Bool { type == .controlledDifferential || type == .doubleDifferential || type == .tripleDifferential }
    public var usesBrakes: Bool { type != .hydrostatic }
    /// Share of the engine's power thrown away as heat in a steady turn.
    public var turnLoss: Double { [0.45,0.30,0.12,0.10,0.20][index] }
    public var straightEfficiency: Double { [0.99,0.97,0.96,0.955,0.95][index] }
    /// Share of a track's drive torque the steering brake has to hold.
    public var brakeShare: Double { [1,0.55,0.35,0.30,0][index] }
    /// Length of each side's unit along the cross shaft, in metres.
    public var unitLength: Double { [0.20,0.19,0.21,0.23,0.18][index] }
    public var mass: Double {
        let drums = 2*(28+150*brakeDrum/2)
        return [drums,120+drums,220+drums,300+drums,380][index]
    }
}

// MARK: - Final drive

public struct FinalDrive: Codable, Equatable {
    public var type = FinalDriveType.spur
    public var ratio = 8.0
    public var sprocketTeeth = 13
    public var sprocketDiameter = 0.66
    public init() {}
    private enum CodingKeys: String, CodingKey { case type, ratio, sprocketTeeth, sprocketDiameter }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self), stock = FinalDrive()
        type = try c.decodeIfPresent(FinalDriveType.self,forKey:.type) ?? stock.type
        ratio = try c.decodeIfPresent(Double.self,forKey:.ratio) ?? stock.ratio
        sprocketTeeth = try c.decodeIfPresent(Int.self,forKey:.sprocketTeeth) ?? stock.sprocketTeeth
        sprocketDiameter = try c.decodeIfPresent(Double.self,forKey:.sprocketDiameter) ?? stock.sprocketDiameter
    }
    /// Reductions in series. A spur pair runs out of room above 6 : 1, a planetary set above 9 : 1, a chain above 4.5 : 1.
    public var stages: Int {
        switch type {
        case .spur: return ratio > 6 ? 2 : 1
        case .epicyclic: return ratio > 9 ? 2 : 1
        case .chain: return ratio > 4.5 ? 2 : 1
        }
    }
    public var efficiency: Double { pow([0.985,0.975,0.95][FinalDriveType.allCases.firstIndex(of:type)!],Double(stages)) }
    /// Width of each housing across the vehicle, in metres. It has to fit between the hull side and the sprocket.
    public var thickness: Double {
        switch type {
        case .spur: return 0.13+0.03*Double(stages-1)
        case .epicyclic: return 0.11
        case .chain: return 0.09+0.03*Double(stages-1)
        }
    }
    /// Kilograms for one side, sized by the torque it carries to the sprocket.
    public func mass(sprocketTorque: Double) -> Double {
        (40+sprocketTorque/450)*[1,0.8,0.6][FinalDriveType.allCases.firstIndex(of:type)!]*(1+0.15*Double(stages-1))
    }
}

// MARK: - Performance

/// What the whole train does with the engine's output: speeds, pull, losses, efforts on the driver's controls, masses.
public struct DrivetrainPerformance {
    public let engine: EnginePerformance
    public let gears: GearSet
    public let clutchMargin: Double
    public let gearMargin: Double
    /// Kilometres an hour in each forward gear at governed speed, and in reverse.
    public let speeds: [Double]
    public let reverseSpeed: Double?
    /// Engine speed just after an upshift from governed speed in the widest step, and the share of rated power left there.
    public let shiftDrop: (rpm: Double, power: Double)
    /// Engine to sprockets, driving straight.
    public let efficiency: Double
    /// Newtons at both sprockets in first gear at the torque peak.
    public let tractiveEffort: Double
    /// Newton metres at each sprocket in first gear.
    public let sprocketTorque: Double
    /// Kilograms-force on a steering lever or the wheel rim to hold a turn in first gear.
    public let steeringEffort: Double
    public let masses: (clutch: Double, gearbox: Double, steering: Double, finalDrives: Double)

    public init(_ d: VehicleDesign) {
        let p = d.powertrain
        engine = EnginePerformance(p.engine)
        gears = GearSet(p.gearbox)
        let peak = engine.peakTorque.torque, rated = engine.rated
        clutchMargin = p.clutch.torqueCapacity/max(1,peak)
        gearMargin = p.gearbox.torqueCapacity/max(1,peak*p.clutch.stallMultiplication)
        let rim = Double.pi*p.finalDrive.sprocketDiameter*p.clutch.speedRatio
        func speed(_ ratio: Double) -> Double { rated.rpm/60*rim/(ratio*p.finalDrive.ratio)*3.6 }
        speeds = gears.forward.map { speed($0.ratio) }
        reverseSpeed = gears.reverse.map { speed($0.ratio) }
        let steps = zip(gears.forward,gears.forward.dropFirst()).map { $0.ratio/$1.ratio }
        let widest = steps.max() ?? 1
        let dropRPM = rated.rpm/widest
        let dropPower = EnginePerformance.point(p.engine,rpm:max(600,dropRPM)).power/max(1,rated.power)
        shiftDrop = (dropRPM,dropPower)
        efficiency = p.clutch.efficiency*p.gearbox.efficiency*p.steering.straightEfficiency*p.finalDrive.efficiency
        let first = gears.forward.first?.ratio ?? 1
        sprocketTorque = peak*p.clutch.stallMultiplication*first*p.finalDrive.ratio*efficiency/2
        tractiveEffort = 2*sprocketTorque/(p.finalDrive.sprocketDiameter/2)
        if p.steering.usesBrakes {
            let held = peak*p.clutch.stallMultiplication*first/2*p.steering.brakeShare
            steeringEffort = held/(p.steering.brakeDrum/2*95)/9.81
        } else { steeringEffort = 3 }
        masses = (p.clutch.mass,p.gearbox.mass(rails:gears.rails),p.steering.mass,2*p.finalDrive.mass(sprocketTorque:sprocketTorque))
    }
}

// MARK: - The driver's station

/// Where a driver sits and what they hold: the steering asset's attachment points for a future driver figure. Every frame
/// is in vehicle space (x forward, y up, z to the right). `forward` is the way a part faces or is pushed; `up` completes
/// its orientation. The driver faces the front of the vehicle whichever end the sprockets are at.
public struct DriverStation: Equatable {
    public struct Frame: Equatable {
        public let position: SIMD3<Double>, forward: SIMD3<Double>, up: SIMD3<Double>
        public init(_ position: SIMD3<Double>,forward: SIMD3<Double> = SIMD3(1,0,0),up: SIMD3<Double> = SIMD3(0,1,0)) {
            self.position = position; self.forward = forward; self.up = up
        }
    }
    public enum Controls: Equatable { case levers, wheel }
    public let controls: Controls
    /// The hip joint of the seated driver (the seat's H-point).
    public let seat: Frame
    /// Height of the seat pan above the floor plate, in metres.
    public let seatPan: Double
    public let leftGrip: Frame, rightGrip: Frame
    /// Absent when the clutch is a fluid coupling or a converter.
    public let clutchPedal: Frame?
    public let brakePedal: Frame, throttlePedal: Frame
    /// The gear lever's knob. When the gearbox's own lever is out of reach, a remote lever stands by the driver's left thigh.
    public let gearKnob: Frame
    public let remoteGearLever: Bool
    /// Where the driver's eyes are, for vision blocks and periscopes.
    public let eye: SIMD3<Double>
    /// Room between the crown of the driver's head and the underside of the roof, in metres. Negative when it does not fit.
    public let headroom: Double
    /// False when the seat cannot go between the gearbox and the hull side.
    public let fitsBeside: Bool
    /// The space the seated driver and the controls take.
    public let box: EngineBox
    /// The driver sits left of the centreline.
    public static let side = -1.0
}

// MARK: - Layout in the hull

/// Where every part of the train sits. The gearbox keeps the original asset's own space (x right, y towards the engine,
/// z up, origin on the input flange face) and maps into vehicle space with the same proper rotation as the engine, so
/// its input always faces the engine and its cross shaft lies across the hull at the sprocket end.
public struct DrivetrainLayout {
    public struct Part: Equatable { public let component: Component; public let box: EngineBox }
    public let direction: Double
    /// Gear size relative to the original box.
    public let k: Double
    public let gears: GearSet
    public let bellLength: Double, bellRadius: Double
    public let caseFront: Double, stackStart: Double, stackEnd: Double, caseRear: Double, apex: Double
    public let shaftSpacing: Double, caseHalf: Double, caseTop: Double, caseBottom: Double, footZ: Double
    public let barrelHalf: Double, barrelRadius: Double, shifterY: Double
    public let origin: SIMD3<Double>
    /// The middle of the cross shaft.
    public let cross: SIMD3<Double>
    /// Radius of the steering units round the cross shaft, and the span of each along it (distance from the centreline).
    public let steeringRadius: Double, steeringInner: Double, steeringOuter: Double
    /// Metres the steering units lack between the bevel housing and the final drives. Zero when they fit.
    public let steeringShortfall: Double
    /// Gap under the steering units to the floor plate. Negative when the drums would go through it.
    public let steeringFloorClearance: Double
    /// The right sprocket's centre. The left one mirrors it across the centreline.
    public let sprocket: SIMD3<Double>
    /// Final drive shafts in the side view (x, y): input from the steering, output to the sprocket, and the second-stage
    /// shaft when there is one. Radii of the housing round each.
    public let finalInput: SIMD2<Double>, finalOutput: SIMD2<Double>, finalMiddle: SIMD2<Double>?
    public let finalRadii: SIMD3<Double>
    /// Distances from the centreline. The final drives stand against the inside of the hull sides and their output shafts
    /// pass through the plate to the sprockets: inner and outer faces of the housings, the hull side's inner face and outer
    /// skin, the sprocket hub's inner face.
    public let finalInner: Double, finalOuter: Double, hullInside: Double, hullSkin: Double, hubInner: Double
    /// Gap from the bottom of the final drive housings to the floor plate. Negative when the big wheel would go through it.
    public let finalFloorClearance: Double
    /// Propeller shaft ends: the engine's output flange and the gearbox input flange.
    public let engineOutput: SIMD3<Double>, gearboxInput: SIMD3<Double>
    public let driver: DriverStation
    /// Boxes in vehicle space for picking, clearance and the engine's range: only the parts fitted in the hull.
    public let parts: [Part]
    /// Parts fitted in the hull, and the shafts run between fitted parts. The layout places every part whether it is
    /// fitted or not, so a part goes where the others expect it.
    public let fitted: Set<Component>, connected: Set<ShaftLink>

    public let routing:ShaftRouting, interior:HullInterior
    public let setback:Double, maximumSetback:Double
    public static let shaftRadius = 0.045

    public init(_ d: VehicleDesign) {
        let p = d.powertrain
        interior=HullInterior(d); routing=p.shaftRouting ?? ShaftRouting()
        fitted = p.fitted; connected = Set(ShaftLink.allCases.filter(p.isConnected))
        direction = d.runningGear.sprocket == .front ? 1 : -1
        k = p.gearbox.scale
        gears = GearSet(p.gearbox)
        switch p.clutch.type {
        case .dryMultiPlate, .wetMultiPlate: bellLength = 0.268+0.018*Double(p.clutch.plates-3); bellRadius = 0.258
        case .fluidCoupling: bellLength = 0.30; bellRadius = 0.29
        case .torqueConverter: bellLength = 0.36; bellRadius = 0.31
        }
        caseFront = -(bellLength-0.006)
        stackStart = caseFront-0.038*k
        let rails = Double(gears.rails)
        stackEnd = stackStart-rails*0.164*k-(rails-1)*0.030*k
        caseRear = stackEnd-0.035*k
        apex = caseRear-0.20*k
        shaftSpacing = 0.21*k
        caseHalf = 0.235*k; caseTop = 0.17*k; caseBottom = -0.43*k; footZ = -0.46*k
        barrelHalf = 0.31*k; barrelRadius = 0.19*k
        shifterY = (stackStart+stackEnd)/2

        // Steering units round the cross shaft, which sits where the gearbox's feet put it.
        let s = p.steering
        switch s.type {
        case .clutchAndBrake: steeringRadius = s.brakeDrum/2+0.012
        case .controlledDifferential, .doubleDifferential, .tripleDifferential: steeringRadius = max(0.20,s.brakeDrum/2+0.03)
        case .hydrostatic: steeringRadius = 0.16
        }
        let floor = interior.floorHeight, dir = direction
        let originY = floor-footZ, crossY = originY-shaftSpacing
        let reach = max(barrelRadius,steeringRadius)
        let room = interior.bounds(from:crossY-reach,to:crossY+reach)
        let track = TrackLayout(d)
        let sprocketX = direction*Double(track.driveX), sprocketY = Double(track.endY)+HullInterior.trackLift
        sprocket = SIMD3(sprocketX,sprocketY,Double(track.offset))
        let stockX = direction > 0 ? min(sprocketX,room.front-reach-0.02) : max(sprocketX,room.rear+reach+0.02)


        // Final drives: a housing on each side from the steering output down or across to the sprocket shaft.
        let f = p.finalDrive
        let input = SIMD2(stockX,crossY), output = SIMD2(sprocketX,sprocketY)
        finalInput = input; finalOutput = output
        let span = simd_distance(input,output)
        var middle: SIMD2<Double>?
        var radii: SIMD3<Double>
        switch f.type {
        case .spur where f.stages == 1 && span >= 0.2:
            radii = SIMD3(max(0.08,span/(1+f.ratio)+0.04),max(0.14,span*f.ratio/(1+f.ratio)+0.04),0)
        case .spur, .chain:
            // A second shaft above the line between the two, far enough from both for its gears.
            let along = span > 1e-6 ? (output-input)/span : SIMD2(1,0)
            var normal = SIMD2(-along.y,along.x); if normal.y < 0 { normal = -normal }
            let gap = f.type == .chain ? 0.30 : 0.24
            let m = (input+output)/2+normal*sqrt(max(0,gap*gap-span*span/4))
            let stage = sqrt(f.ratio), a = simd_distance(input,m), b = simd_distance(m,output)
            if f.type == .chain {
                // The driven sprocket grows with its own stage's ratio.
                let perStage = f.stages > 1 ? stage : f.ratio
                radii = SIMD3(0.08,max(0.10,0.05+0.045*perStage),0.10)
                if f.stages > 1 { middle = m }
            } else {
                middle = m
                radii = SIMD3(a/(1+stage)+0.035,b*stage/(1+stage)+0.04,max(a*stage/(1+stage),b/(1+stage))+0.035)
            }
        case .epicyclic:
            radii = SIMD3(0.09,0.15+0.008*f.ratio,0)
        }
        finalMiddle = middle; finalRadii = radii
        var lows = [input.y-radii.x,output.y-radii.y], highs = [input.y+radii.x,output.y+radii.y]
        if let m = middle { lows.append(m.y-radii.z); highs.append(m.y+radii.z) }
        finalFloorClearance = lows.min()!-floor
        let wall = interior.bounds(from:max(floor,lows.min()!),to:min(interior.ceiling,highs.max()!)).half
        hullInside = wall
        hullSkin = wall+HullInterior.plate
        hubInner = max(hullSkin+0.02,Double(track.offset-track.width*0.41))
        finalOuter = wall-0.005
        finalInner = finalOuter-f.thickness
        // Each steering unit bolts to the bevel housing; a short coupling carries its output on to the final drive.
        steeringInner = barrelHalf
        steeringOuter = barrelHalf+s.unitLength
        steeringShortfall = max(0,steeringOuter+0.03-finalInner)
        steeringFloorClearance = crossY-steeringRadius-floor

        let placement = d.enginePlacement
        engineOutput = placement.vehicle(SIMD3(0,placement.layout.outputFace,0))
        let extents=placement.layout.boxes.map { placement.vehicle($0) }
        let nearestEngineFace=extents.map { dir>0 ? $0.max.x : -$0.min.x }.max() ?? dir*engineOutput.x
        let shaftSpace=Self.engineClearance(forRise:originY-engineOutput.y)
        let roomToEngine=dir*stockX+apex-nearestEngineFace-shaftSpace-0.001
        let roomInHull=dir>0 ? stockX-room.rear-reach : room.front-stockX-reach
        maximumSetback=finalInner-steeringOuter>=0.07 ? max(0,min(1.20,roomToEngine,roomInHull)):0
        setback=routing.setback>=0.45 && maximumSetback>=0.45 ? min(maximumSetback,routing.setback):0
        let crossX=stockX-dir*setback
        cross=SIMD3(crossX,crossY,0)
        let o=SIMD3(crossX+dir*apex,originY,0)
        origin=o
        gearboxInput = SIMD3(o.x-dir*0.02,o.y,o.z)

        // Parts, before the driver, so the driver can sit clear of them.
        func v(_ q: SIMD3<Double>) -> SIMD3<Double> { o+SIMD3(-dir*q.y,q.z,-dir*q.x) }
        func g(_ lo: SIMD3<Double>,_ hi: SIMD3<Double>) -> EngineBox { EngineBox(v(lo),v(hi)) }
        var parts: [Part] = [
            Part(component:.gearbox,box:g(SIMD3(-bellRadius,0,-bellRadius),SIMD3(bellRadius,-bellLength,bellRadius))),
            Part(component:.gearbox,box:g(SIMD3(-caseHalf-0.02,caseFront,footZ),SIMD3(caseHalf+0.02,caseRear,caseTop+0.03))),
            Part(component:.gearbox,box:g(SIMD3(-barrelHalf,apex-barrelRadius,footZ),SIMD3(barrelHalf,caseRear,-shaftSpacing+barrelRadius))),
        ]
        for side in [-1.0,1.0] {
            let z0 = side*steeringInner, z1 = side*steeringOuter
            parts.append(Part(component:.steering,box:EngineBox(SIMD3(crossX-steeringRadius,crossY-steeringRadius,z0),
                                                               SIMD3(crossX+steeringRadius,crossY+steeringRadius+(s.usesBrakes ? 0.14 : 0.04),z1))))
            var xs = [input.x-radii.x,input.x+radii.x,output.x-radii.y,output.x+radii.y]
            if let m = middle { xs += [m.x-radii.z,m.x+radii.z] }
            parts.append(Part(component:.finalDrive,box:EngineBox(SIMD3(xs.min()!,max(floor,lows.min()!),side*finalInner),
                                                                 SIMD3(xs.max()!,highs.max()!,side*finalOuter))))
        }

        // The driver sits behind the steering at the sprocket end, or at the front when the sprockets are at the rear.
        let roofInner = interior.ceiling-d.hull.roof.thickness/1000
        let seatPan = max(0.10,min(0.38,roofInner-floor-1.03))
        let pedalX: Double
        if dir > 0 {
            let frontParts = parts.filter { $0.component == .steering || $0.component == .finalDrive }.map(\.box.min.x)
            pedalX = (frontParts.min() ?? crossX)-0.08
        } else {
            pedalX = interior.bounds(from:floor,to:floor+0.45).front-0.12
        }
        let legReach = 0.80+(0.38-seatPan)*0.6
        let hipY = floor+seatPan+0.10
        let lateral = interior.bounds(from:floor,to:hipY+0.6).half
        let zd = DriverStation.side*(lateral-0.03-0.22)
        let hip = SIMD3(pedalX-0.05-legReach,hipY,zd)
        let besideGearbox = dir > 0 && hip.x+0.3 > min(o.x,crossX)-0.1 ? caseHalf+0.02 : 0
        let fitsBeside = abs(zd)-0.22 >= besideGearbox-1e-9
        let shoulder = hip+SIMD3(-0.04,0.50,0.19)
        let gearboxKnob = v(SIMD3(0,shifterY,caseTop+0.018+0.07+0.33))
        let remote = simd_distance(gearboxKnob,shoulder) > 0.75
        // A remote lever stands by the driver's left thigh, against the hull side, linked to the gearbox by rods.
        let knob = remote ? hip+SIMD3(0.15,0.25,-0.20) : gearboxKnob
        let wheel = s.usesWheel
        let grip = wheel ? SIMD3(0.46,0.36,0.0) : SIMD3(0.42,0.28,0.0)
        // Pedal pads lean forward at 60°: `forward` is the push into the pad, `up` runs up its face.
        let pedalY = floor+0.10, push = SIMD3(0.866,-0.5,0.0), padUp = SIMD3(0.5,0.866,0.0)
        driver = DriverStation(
            controls:wheel ? .wheel : .levers,
            seat:.init(hip),seatPan:seatPan,
            leftGrip:.init(hip+grip+SIMD3(0,0,-0.19),forward:SIMD3(0,0,-1)),rightGrip:.init(hip+grip+SIMD3(0,0,0.19),forward:SIMD3(0,0,1)),
            clutchPedal:p.clutch.isFriction ? .init(SIMD3(pedalX,pedalY,zd-0.12),forward:push,up:padUp) : nil,
            brakePedal:.init(SIMD3(pedalX,pedalY,zd+0.01),forward:push,up:padUp),
            throttlePedal:.init(SIMD3(pedalX,pedalY,zd+0.13),forward:push,up:padUp),
            gearKnob:.init(knob),remoteGearLever:remote,
            eye:hip+SIMD3(0.10,0.70,0),
            headroom:roofInner-(floor+seatPan+1.0),
            fitsBeside:fitsBeside,
            box:EngineBox(SIMD3(hip.x-0.26,floor,zd-0.23),SIMD3(pedalX+0.06,floor+seatPan+1.0,zd+0.23)))
        parts.append(Part(component:.steering,box:driver.box))
        self.parts = parts.filter { p.fitted.contains($0.component) }
    }

    static func engineClearance(forRise rise:Double)->Double {
        max(0.30,abs(rise)/tan(10 * .pi/180))
    }

    /// Gearbox space to vehicle space.
    public func vehicle(_ q: SIMD3<Double>) -> SIMD3<Double> { origin+SIMD3(-direction*q.y,q.z,-direction*q.x) }
    public var shaftLength: Double {shaft(.propeller).length}
    public var shaftAngle: Double {shaft(.propeller).jointAngle}

}

public struct DrivetrainFit: Equatable {
    /// Smallest gap between the propeller shaft and any turret basket above it, in metres. Nil when no basket is over it.
    public let shaftUnderBasket: Double?
    /// Turrets whose baskets hang into the transmission, the steering, the final drives or the driver.
    public let fouledTurrets: [Int]
}

public extension VehicleDesign {
    var drivetrainLayout: DrivetrainLayout { DrivetrainLayout(self) }

    func drivetrainFit() -> DrivetrainFit {
        let l = drivetrainLayout, deckY = RoofDeck(hull).height+HullInterior.benchLift
        var gap: Double?
        var fouled: [Int] = []
        for i in 0..<mountCount {
            let t = self[mount:i], r = t.ring.diameter/2, bottom = deckY-t.basket.depth
            if l.connected.contains(.propeller),let clearance=l.shaft(.propeller).clearance(below:bottom,center:t.ring.center,basketRadius:r) {
                gap=min(gap ?? .infinity,clearance)
            }
            let clash = l.parts.contains { part in
                guard part.box.max.y > bottom else { return false }
                let cx = min(max(t.ring.position,part.box.min.x),part.box.max.x), cz = min(max(t.ring.lateral,part.box.min.z),part.box.max.z)
                return hypot(cx-t.ring.position,cz-t.ring.lateral) < r
            }
            if clash { fouled.append(i) }
        }
        return DrivetrainFit(shaftUnderBasket:gap,fouledTurrets:fouled)
    }
}
