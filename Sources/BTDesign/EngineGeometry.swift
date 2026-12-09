import Foundation

// The proportions of one engine, from which every asset is built. Engine space follows the original V12 asset: x across to
// the right seen from the flywheel, y along the crank towards the timing gears, z up, origin on the crank axis halfway along
// the block. An opposed-piston engine's origin is midway between its two cranks, a gas turbine's on its output shaft. Every
// length of the original 150 × 180 mm V12 scales with the bore (`kb`) or the crank's swing (`kc`).

/// A bank of cylinders in its own frame: u across the bank towards its exhaust side, y along the crank, w out along the bores.
/// A radial's cylinders are banks of one.
public struct EngineBank {
    public let index: Int
    /// The bores' lean from upright, towards +x, in radians. A leaned inline or opposed-piston bank leans towards -x, so its
    /// intake side, which carries the pump and blower, rises.
    public let angle: Double
    /// Which way u runs: +1 puts the exhaust side towards +x on an upright bank.
    public let mirror: Double
    /// Crank-axis positions of the bank's cylinders, front first.
    public let cylinders: [Double]

    public func point(_ u: Double,_ y: Double,_ w: Double) -> SIMD3<Double> {
        let x = mirror*u
        return SIMD3(x*cos(angle)+w*sin(angle),y,-x*sin(angle)+w*cos(angle))
    }
    /// Along the bores, outwards.
    public var axis: SIMD3<Double> { SIMD3(sin(angle),0,cos(angle)) }
    /// Across the bank, towards the exhaust side.
    public var out: SIMD3<Double> { SIMD3(mirror*cos(angle),0,-mirror*sin(angle)) }
    /// The bank's (u, w) for an engine-space point across the crank.
    public func local(_ x: Double,_ z: Double) -> SIMD2<Double> { SIMD2(x*out.x+z*out.z,x*axis.x+z*axis.z) }
}

/// Where a part sits and which way it faces: `across` and `up` span its cross-section, and it runs along y.
public struct EngineFrame {
    public let origin: SIMD3<Double>, across: SIMD3<Double>, up: SIMD3<Double>
    public init(_ origin: SIMD3<Double>,across: SIMD3<Double> = SIMD3(1,0,0),up: SIMD3<Double> = SIMD3(0,0,1)) {
        self.origin = origin; self.across = across; self.up = up
    }
    public func point(_ u: Double,_ y: Double,_ w: Double) -> SIMD3<Double> { origin+u*across+SIMD3(0,y,0)+w*up }
}

public struct EngineGeometry {
    public let engine: Engine
    /// Bore scale and crank-swing scale against the original V12.
    public let kb: Double, kc: Double
    public let crankRadius: Double, rod: Double, pitch: Double, blockHalf: Double
    public let banks: [EngineBank]
    /// Heights along each bore from the crank axis: the block's deck, the top of the head and of the valve covers.
    public let deck: Double, headTop: Double, coverTop: Double
    /// Along the bore: where the exhaust and intake manifolds meet their ports.
    public let exhaustW: Double, intakeW: Double
    /// Air-cooled engines: where the crankcase's pads end and the finned barrels begin.
    public let barrelBase: Double
    /// The block casting across a bank (liquid-cooled), or the crankcase pad under each barrel (air-cooled).
    public let blockIn: Double, blockOut: Double
    public let crankcaseHalf: Double, railZ: Double, sumpTop: Double, sumpBottom: Double, sumpBottomHalf: Double
    public let hasSump: Bool
    public let flywheelRadius: Double, housingDepth: Double
    /// The flywheel housing's rear face, the face of the output flange, and the back of the starter.
    public let face: Double, outputFace: Double, starterEnd: Double
    /// The face of the timing case, and the front of the crank's damper.
    public let caseFront: Double, front: Double
    public let feetFront: Double, feetRear: Double, feetX: Double, feetZ: Double
    /// Opposed-piston engines: from the middle of the cylinders out to each crank.
    public let crankOffset: Double
    /// Radials: the crankcase's radius and each row's place along the crank.
    public let radialCase: Double, rowPositions: [Double]
    /// Gas turbines: size against a five-kilogram-a-second engine.
    public let turbineScale: Double
    public let starterAngle = 115 * Double.pi/180

    public init(_ e: Engine) {
        engine = e
        let kb = e.bore/0.150
        self.kb = kb
        crankRadius = e.stroke/2
        let kc = (crankRadius+0.08*kb)/0.17
        self.kc = kc
        rod = 1.78*e.stroke
        let air = e.isAirCooled, n = e.perBank, gear = e.effectiveValvetrain
        turbineScale = (e.airflow/5).squareRoot()

        // Cylinder spacing along the crank, and how far each bank's rods sit along their shared crankpins.
        let pitch: Double
        switch e.arrangement {
        case .opposedPiston: pitch = 0.205*kb
        case .radial, .turbine: pitch = 0
        default: pitch = (air ? 0.215 : 0.190)*kb*(gear == .sleeve ? 1.05 : 1)
        }
        self.pitch = pitch
        let stagger: Double
        var offsets: [Double]
        switch e.arrangement {
        case .vee: stagger = 0.025*kb; offsets = [-stagger,stagger]
        case .flat: stagger = 0.06*kb; offsets = [-stagger,stagger]
        case .broadArrow: stagger = 0.025*kb; offsets = [stagger,0,-stagger]
        case .x: stagger = 0.025*kb; offsets = [-stagger,stagger,stagger/3,-stagger/3]
        default: stagger = 0; offsets = [0]
        }
        func row(_ offset: Double) -> [Double] { (0..<n).map { (Double(n)/2-0.5-Double($0))*pitch+offset } }

        // Banks round the crank.
        let half = e.bankAngle/2 * .pi/180, full = e.bankAngle * .pi/180
        var banks: [EngineBank] = []
        switch e.arrangement {
        case .inline, .opposedPiston:
            banks = [EngineBank(index:0,angle:-e.lean * .pi/180,mirror:-1,cylinders:row(0))]
        case .vee:
            banks = [EngineBank(index:0,angle:half,mirror:1,cylinders:row(offsets[0])),
                     EngineBank(index:1,angle:-half,mirror:-1,cylinders:row(offsets[1]))]
        case .flat:
            banks = [EngineBank(index:0,angle:.pi/2,mirror:1,cylinders:row(offsets[0])),
                     EngineBank(index:1,angle:-.pi/2,mirror:-1,cylinders:row(offsets[1]))]
        case .broadArrow:
            banks = [EngineBank(index:0,angle:-full,mirror:-1,cylinders:row(offsets[0])),
                     EngineBank(index:1,angle:0,mirror:1,cylinders:row(offsets[1])),
                     EngineBank(index:2,angle:full,mirror:1,cylinders:row(offsets[2]))]
        case .x:
            banks = [EngineBank(index:0,angle:half,mirror:1,cylinders:row(offsets[0])),
                     EngineBank(index:1,angle:-half,mirror:-1,cylinders:row(offsets[1])),
                     EngineBank(index:2,angle:.pi-half,mirror:-1,cylinders:row(offsets[2])),
                     EngineBank(index:3,angle:-(.pi-half),mirror:1,cylinders:row(offsets[3]))]
        case .radial:
            let spacing = 0.25*kb
            let rows: [Double] = e.rows > 1 ? [spacing/2,-spacing/2] : [0]
            for (r,y) in rows.enumerated() {
                for k in 0..<n {
                    let a = 2 * Double.pi*Double(k)/Double(n)+(r == 1 ? Double.pi/Double(n) : 0)
                    banks.append(EngineBank(index:banks.count,angle:a,mirror:1,cylinders:[y]))
                }
            }
        case .turbine:
            break
        }
        self.banks = banks
        rowPositions = e.arrangement == .radial ? (e.rows > 1 ? [0.125*kb,-0.125*kb] : [0]) : []
        radialCase = max(0.20*kc,0.031*Double(n)*kb)

        // Heights along the bore, by valve gear. Finned air-cooled heads stand taller. An opposed-piston engine has no heads:
        // its exhaust ports open near one crank and its intake ports near the other, and its manifolds stand there.
        let opposed = e.arrangement == .opposedPiston
        let crankOffset = opposed ? crankRadius+rod+0.055*kb : 0
        self.crankOffset = crankOffset
        let deck = opposed ? 0.30*crankOffset-0.061*kb : crankRadius+rod+0.095*kb
        self.deck = deck
        var head: Double, cover: Double
        switch gear {
        case nil: head = 0.10; cover = 0.035
        case .sideValve?: head = 0.07; cover = 0
        case .sleeve?: head = 0.12; cover = 0.04
        case .pushrod?: head = 0.125; cover = e.valves == .four ? 0.095 : 0.085
        case .overheadCam?: head = 0.140; cover = e.valves == .four ? 0.145 : 0.105
        case .twinCam?: head = 0.140; cover = e.valves == .four ? 0.16 : 0.13
        }
        if air { head = max(head,0.15) }
        if opposed { head = 0; cover = 0 }
        headTop = deck+head*kb
        coverTop = headTop+cover*kb
        switch gear {
        case nil where opposed: exhaustW = 0.30*crankOffset
        case nil: exhaustW = deck-0.11*kb
        case .sideValve?: exhaustW = deck-0.05*kb
        case .sleeve?: exhaustW = deck-0.04*kb
        default: exhaustW = deck+0.061*kb
        }
        if opposed { intakeW = -0.30*crankOffset }
        else if e.isTwoStroke { intakeW = deck-0.16*kb }
        else if gear == .sideValve { intakeW = deck-0.06*kb }
        else if gear == .sleeve { intakeW = deck-0.05*kb }
        else { intakeW = deck+0.05*kb }
        barrelBase = air ? deck-e.stroke-0.12*kb : deck
        blockIn = air ? -0.105*kb : -0.120*kb
        blockOut = air ? 0.105*kb : 0.125*kb

        // Crankcase and sump; an inline's crankcase is narrower, X and radial engines carry their oil in a dry sump.
        crankcaseHalf = (e.arrangement == .inline ? 0.24 : 0.30)*kc
        railZ = 0.10*kc; sumpTop = -0.17*kc; sumpBottom = -0.33*kc
        sumpBottomHalf = 0.226*kc*(e.arrangement == .inline ? 0.8 : 1)
        hasSump = [.inline,.vee,.flat,.broadArrow].contains(e.arrangement)

        // Length along the crank: the block, the timing case in front and the flywheel housing behind.
        switch e.arrangement {
        case .opposedPiston:
            blockHalf = Double(n)/2*pitch+0.06*kb
            housingDepth = 0.16*kb
            caseFront = blockHalf+0.07*kb
            front = caseFront+0.08*kb
        case .radial:
            blockHalf = Double(e.rows)*0.25*kb/2+0.12*kb
            housingDepth = 0.15*kb
            caseFront = blockHalf+0.30*kb
            front = caseFront+0.06*kb
        case .turbine:
            blockHalf = 0.45*turbineScale
            housingDepth = 0.30*turbineScale
            caseFront = 0.80*turbineScale
            front = caseFront
        default:
            blockHalf = Double(n)/2*pitch+0.02*kb+stagger
            housingDepth = 0.135*kb
            caseFront = blockHalf+0.09*kb
            front = caseFront+0.095*kb
        }
        flywheelRadius = e.arrangement == .radial ? max(0.302*kc,radialCase*1.15) : 0.302*kc
        face = -(blockHalf+housingDepth)
        outputFace = face-(e.arrangement == .turbine ? 0.04 : 0.045*kb)
        starterEnd = face-0.21*kb
        feetFront = blockHalf-0.195*kb
        feetRear = -(blockHalf+0.067*kb)
        if opposed {
            // On the lower crank's housing, or either side of both when the block lies flat.
            let a = e.lean * .pi/180
            feetX = max(0.40*kc,crankOffset*sin(a)+0.12*kc)
            feetZ = -crankOffset*cos(a)-0.12*kc
        } else {
            feetX = (e.arrangement == .inline ? 0.34 : 0.40)*kc
            feetZ = -0.12*kc
        }
    }

    // MARK: Anchors shared between assets

    public var isVeeLike: Bool { [.vee,.broadArrow,.x].contains(engine.arrangement) }
    /// The banks above the crank, where the vee's pump, blower and intercooler go.
    public var upperBanks: [EngineBank] { banks.filter { abs($0.angle) < .pi/2-0.01 } }

    /// The injector on a bank's cylinder: its body runs from `base` to `tip`, and the pipe from the pump lands at `inlet`.
    public func injector(_ b: EngineBank,_ y: Double) -> (base: SIMD3<Double>, tip: SIMD3<Double>, inlet: SIMD3<Double>) {
        let k = kb
        if engine.arrangement == .opposedPiston {
            // Into the side of the liner, where the pistons meet.
            return (b.point(-0.16*k,y,0),b.point(-0.215*k,y,0.01*k),b.point(-0.225*k,y,0.02*k))
        }
        if engine.combustion == .prechamber && !engine.isSpark && engine.effectiveValvetrain?.hasHeadValves == true {
            let base = b.point(-0.139*k,y,headTop-0.06*k), tip = b.point(-0.178*k,y,headTop-0.06*k)
            return (base,tip,b.point(-0.172*k,y,headTop-0.055*k))
        }
        if engine.effectiveValvetrain?.hasHeadValves == true || engine.isAirCooled {
            let base = b.point(-0.128*k,y,headTop-0.035*k), tip = b.point(-0.168*k,y,headTop+0.02*k)
            return (base,tip,b.point(-0.18*k,y,headTop+0.025*k))
        }
        // Low heads: straight down through the top of the head.
        let base = b.point(-0.03*k,y,headTop-0.01*k), tip = b.point(-0.03*k,y,coverTop+0.045*k)
        return (base,tip,b.point(-0.05*k,y,coverTop+0.05*k))
    }

    /// The bottom of the vee between two neighbouring banks, along its bisector.
    public func valley(_ a: EngineBank,_ b: EngineBank) -> (angle: Double, distance: Double) {
        let gap = abs(a.angle-b.angle)/2
        return ((a.angle+b.angle)/2,-blockIn/max(0.05,sin(gap)))
    }

    /// Where the injection pump runs along the engine: in the vee, on top of a flat, beside an inline or opposed-piston block.
    public var pumpFrame: EngineFrame {
        let k = kb
        switch engine.arrangement {
        case .vee, .x:
            let v = valley(banks[0],banks[1])
            return EngineFrame(SIMD3(0,0,v.distance+0.10*k))
        case .broadArrow:
            let v = valley(banks[0],banks[1]), d = v.distance+0.10*k
            return EngineFrame(SIMD3(d*sin(v.angle),0,d*cos(v.angle)),across:SIMD3(cos(v.angle),0,-sin(v.angle)),up:SIMD3(sin(v.angle),0,cos(v.angle)))
        case .flat:
            return EngineFrame(SIMD3(0,0,blockOut+0.085*k))
        case .opposedPiston:
            let b = banks[0]
            return EngineFrame(b.point(-0.30*k,0,0.25*crankOffset),across:-b.out,up:b.axis)
        default:
            // An inline two-stroke's intake side holds its air box and blower, so its pump goes on the exhaust side.
            let b = banks[0]
            if engine.isTwoStroke { return EngineFrame(b.point(0.30*k,0,0.55*deck),across:b.out,up:b.axis) }
            return EngineFrame(b.point(-0.22*k,0,0.55*deck),across:-b.out,up:b.axis)
        }
    }

    public var carburetted: Bool { engine.isSpark && engine.petrolFeed == .carburettor }

    /// Each bank's air cleaner when it breathes on its own, a canister standing upright.
    public func airCleaner(_ b: EngineBank) -> SIMD3<Double> {
        let lift = SIMD3<Double>(0,0,carburetted ? 0.10*kb : 0)
        // A flat bank's intake side faces up, so its cleaner stands over the head rather than out beyond it.
        if engine.arrangement == .flat { return b.point(-0.41*kb,-(blockHalf+0.09*kb),intakeW)+lift }
        return b.point(-0.19*kb,-(blockHalf+0.09*kb),deck+0.22*kb)+lift
    }
    /// Where a bank's intake log ends at the flywheel end, ready for its air supply.
    public func intakeEnd(_ b: EngineBank) -> SIMD3<Double> {
        let k = kb
        switch engine.aspiration {
        case .natural: return airCleaner(b)-SIMD3(0,0,(carburetted ? 0.19 : 0.08)*k)
        case .supercharged: return b.point(-0.18*k,-blockHalf-0.065*k,deck+0.165*k)
        case .turbocharged, .intercooled: return b.point(-0.18*k,-blockHalf-0.07*k,deck+0.18*k)
        }
    }
    public func exhaustOutlet(_ b: EngineBank) -> SIMD3<Double> {
        if engine.aspiration.isTurbo { return turboCentre(b) }
        if engine.arrangement == .opposedPiston { return b.point(0.26*kb,-blockHalf-0.11*kb,opposedRearReach+0.10*kb) }
        return b.point(0.22*kb,-blockHalf-0.11*kb,deck+0.225*kb)
    }
    /// An opposed-piston engine's turbo stands beyond the crank housing at the exhaust end, clear of the rear gear case.
    public func turboCentre(_ b: EngineBank) -> SIMD3<Double> {
        if engine.arrangement == .opposedPiston { return b.point(0,-(blockHalf+0.11*kb),opposedRearReach+turboRadius+0.02*kb) }
        return b.point(0.24*kb,-(blockHalf+0.11*kb),deck+0.27*kb)
    }
    /// How far along the bores the rear gear case reaches round the exhaust-end crank.
    public var opposedRearReach: Double { crankOffset+0.26*kc }
    public var turboRadius: Double { 0.10*kb }
    /// Which way a bank's turbo shaft runs: from the compressor inboard out to the turbine. An opposed-piston engine's
    /// lies fore and aft beside its crank housing, the compressor forward.
    public func turboAcross(_ b: EngineBank) -> SIMD3<Double> {
        if engine.arrangement == .opposedPiston { return SIMD3(0,-1,0) }
        let c = turboCentre(b)
        return SIMD3(abs(c.x) > 0.02 ? (c.x > 0 ? 1 : -1) : b.out.x >= 0 ? 1 : -1,0,0)
    }

    /// A geared blower over the flywheel housing, feeding every bank.
    public var blower: (centre: SIMD3<Double>, radius: Double, length: Double) {
        let k = kb, r = 0.15*k, y = -(blockHalf+0.04*k)
        switch engine.arrangement {
        case .flat:
            return (SIMD3(0,y,blockOut+0.22*k),r,0.20*k)
        case .inline, .opposedPiston:
            let b = banks[0], w = engine.arrangement == .inline ? deck*0.62 : 0
            return (b.point(-0.34*k,y,w),r,0.20*k)
        default:
            let tops = upperBanks.map { $0.point(-0.08*k,0,coverTop).z }
            let valleyTop = valley(banks[0],banks[1]).distance
            return (SIMD3(0,y,max(valleyTop+0.20*k,(tops.max() ?? coverTop)+0.02*k)),r,0.20*k)
        }
    }

    /// The charge-air cooler: a block over the engine.
    public var intercooler: EngineBox {
        let k = kb
        switch engine.arrangement {
        case .flat:
            let z = blockOut+0.12*k
            return EngineBox(SIMD3(-0.24*k,-blockHalf*0.72,z),SIMD3(0.24*k,blockHalf*0.62,z+0.13*k))
        case .opposedPiston:
            // Against the Roots blower's inlet, outboard of it on the intake side.
            let b = banks[0], w = -0.30*crankOffset
            let corners = [(-0.52*k,w-0.20*k),(-0.66*k,w-0.20*k),(-0.52*k,w+0.20*k),(-0.66*k,w+0.20*k)].map { b.point($0.0,0,$0.1) }
            let lo = corners.reduce(corners[0]) { pointwiseMin($0,$1) }, hi = corners.reduce(corners[0]) { pointwiseMax($0,$1) }
            return EngineBox(SIMD3(lo.x,-blockHalf*0.72,lo.z),SIMD3(hi.x,blockHalf*0.62,hi.z))
        case .inline:
            let b = banks[0], c = b.point(-0.30*k,0,coverTop*0.8)
            return EngineBox(SIMD3(c.x-0.10*k,-blockHalf*0.72,c.z-0.15*k),SIMD3(c.x+0.10*k,blockHalf*0.62,c.z+0.15*k))
        default:
            let inner = upperBanks.map { $0.point(-0.08*k,0,coverTop) }
            let z = inner.map(\.z).max() ?? coverTop
            let half = max(0.10*k,(inner.map { abs($0.x) }.min() ?? 0)+0.03*k)
            return EngineBox(SIMD3(-half,-blockHalf*0.72,z-0.03*k),SIMD3(half,blockHalf*0.62,z+0.10*k))
        }
    }

    // MARK: Which supply assets the engine carries

    /// A pump feeds the injectors of a diesel or a fuel-injected petrol engine. Uniflow two-strokes, opposed-piston engines
    /// aside, carry a unit injector in every head worked from the camshaft instead.
    public var hasInjectionPump: Bool {
        guard engine.isPiston else { return false }
        if engine.isSpark { return engine.petrolFeed == .injection }
        return !(engine.isTwoStroke && engine.arrangement != .opposedPiston && engine.scavenging == .uniflow)
    }
    /// Two-strokes blow their cylinders through with a Roots blower; on a radial that job falls to the geared impeller.
    public var hasRoots: Bool { engine.isTwoStroke && engine.arrangement != .radial }
    /// A geared centrifugal blower: a supercharged four-stroke's, or a radial two-stroke's scavenge impeller.
    public var hasBlower: Bool {
        engine.isPiston && (engine.aspiration == .supercharged && !engine.isTwoStroke || engine.arrangement == .radial && engine.isTwoStroke)
    }
    /// One turbocharger per bank; a radial's single turbo takes the whole collector ring.
    public var turboBanks: [EngineBank] {
        guard engine.isPiston && engine.aspiration.isTurbo else { return [] }
        return engine.arrangement == .radial ? [banks[0]] : banks
    }
    /// Where air enters: an air cleaner on each bank's intake, on each turbo's compressor, or on the one blower.
    public var airCleanerCount: Int {
        guard engine.isPiston else { return 0 }
        if engine.aspiration.isTurbo { return turboBanks.count }
        if hasRoots || hasBlower { return 1 }
        return engine.arrangement == .radial ? 1 : banks.count
    }
    /// A radial's collector ring sends its exhaust up and back, to the turbine when it has one.
    public var radialExhaustOutlet: SIMD3<Double> {
        engine.aspiration.isTurbo ? turboCentre(banks[0]) : SIMD3(0,-blockHalf-0.12*kb,deck+0.24*kb)
    }

    /// Generators hang off the crankcase side where a vee or inline leaves room; elsewhere they sit in front of the
    /// timing case, driven from its gears.
    public var generatorOnSide: Bool { engine.arrangement == .inline || engine.arrangement == .vee }
    /// The side of the crankcase the generator and oil filter hang on: the left, or the side a leaned block leaves clear.
    public var accessorySide: Double { banks.count == 1 && banks[0].angle < -0.01 ? 1 : -1 }
    public var generator: SIMD3<Double> {
        let k = kb
        if generatorOnSide { return SIMD3(accessorySide*(crankcaseHalf+0.135*k),blockHalf-0.09*k,-0.035*kc) }
        switch engine.arrangement {
        case .radial: return SIMD3(-0.45*radialCase,caseFront+0.16*k,0.45*radialCase)
        case .opposedPiston: return banks[0].point(-0.30*k,caseFront+0.16*k,0)
        default: return SIMD3(0,caseFront+0.16*k,max(0.25*k,0.165*kc+0.12*k))
        }
    }
}
