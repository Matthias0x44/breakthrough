import Foundation
import simd
import BTCore

// Cylinder banks: liquid-cooled heads with whatever valve gear the design carries, finned air-cooled barrels and heads,
// a radial's cylinders, and an opposed-piston engine's block, each with its manifolds, injectors or spark plugs.

extension EngineAssetBuilder {
    mutating func bank(_ b: EngineBank) {
        switch e.arrangement {
        case .radial: radialCylinder(b); return
        case .opposedPiston: opposedBlock(b)
        default: if e.isAirCooled { airCylinders(b) } else { liquidHead(b) }
        }
        exhaustManifold(b)
        intakeManifold(b)
        fuelAndIgnition(b)
    }

    /// Where the manifolds meet the bank, across it: the head's sides, or the block's where the ports are in the block.
    var exhaustFace: Double {
        if e.arrangement == .opposedPiston { return k(0.16) }
        if e.isAirCooled { return k(0.11) }
        return g.exhaustW > g.deck ? k(0.15) : g.blockOut
    }
    var intakeFace: Double {
        if e.arrangement == .opposedPiston { return k(-0.16) }
        if e.isAirCooled { return k(-0.11) }
        return g.intakeW > g.deck ? k(-0.14) : g.blockIn
    }

    // MARK: Liquid-cooled heads

    mutating func liquidHead(_ b: EngineBank) {
        let deck = g.deck, top = g.headTop, half = g.blockHalf
        let headOutline = [D2(k(-0.140),deck),D2(k(0.150),deck),D2(k(0.150),top-k(0.012)),D2(k(0.138),top),D2(k(-0.128),top),D2(k(-0.140),top-k(0.012))]
        bankPrism(b,headOutline,-half,half,P.head,.castArmor)
        // Port faces where the manifolds meet the head, or the block when its ports are there.
        for y in b.cylinders {
            if g.exhaustW > deck { bankBox(b,D3(k(0.157),y,g.exhaustW),D3(k(0.016),k(0.078),k(0.056)),P.head,.castArmor) }
            else { bankBox(b,D3(g.blockOut+k(0.008),y,g.exhaustW),D3(k(0.016),k(0.078),k(0.056)),blockPaint,.castArmor) }
            if g.intakeW > deck { bankBox(b,D3(k(-0.147),y,deck+k(0.047)),D3(k(0.016),k(0.070),k(0.050)),P.head,.castArmor) }
            else if !e.isTwoStroke { bankBox(b,D3(g.blockIn-k(0.008),y,g.intakeW),D3(k(0.016),k(0.070),k(0.050)),blockPaint,.castArmor) }
        }
        switch e.effectiveValvetrain {
        case .overheadCam?: camCover(b)
        case .twinCam?: twinCamCover(b)
        case .pushrod?: rockerCover(b)
        case .sleeve?: sleeveGear(b)
        case .sideValve?: sideValveGear(b)
        case nil: headNuts(b)
        }
        // Coolant rail above the exhaust, out to the front.
        for y in b.cylinders { cylinder(b.point(k(0.150),y,top-k(0.015)),b.point(k(0.166),y,top+k(0.015)),k(0.011),P.steel,.bareSteel,sides:6) }
        let rail = Self.fillet([b.point(k(0.166),-half+k(0.04),top+k(0.023)),b.point(k(0.166),half+k(0.085),top+k(0.023)),
                                b.point(k(0.166),half+k(0.145),top+k(0.055)),b.point(k(0.162),half+k(0.16),top+k(0.115))],k(0.04))
        pipe(rail,k(0.016),P.steel,.bareSteel,sides:8)
    }

    /// The cylinders' pitch lines, between and beyond them, for ribs and studs.
    func bulkheads(_ b: EngineBank) -> [Double] { (0...b.cylinders.count).map { b.cylinders[0]+g.pitch/2-Double($0)*g.pitch } }

    /// One overhead camshaft: the original's ribbed red cover, with a name plate on the first bank and the filler on the second.
    mutating func camCover(_ b: EngineBank) {
        let top = g.headTop, cover = g.coverTop, half = g.blockHalf
        let shoulder = cover-k(e.valves == .four ? 0.030 : 0.022)
        let outline = [D2(k(-0.105),top+k(0.008)),D2(k(0.115),top+k(0.008)),D2(k(0.115),shoulder),D2(k(0.090),cover),D2(k(-0.080),cover),D2(k(-0.105),shoulder)]
        bankPrism(b,outline,-half+k(0.010),half-k(0.010),P.accent,.metal)
        gasket(b,-0.113,0.123)
        for u in [-0.03,0.04] { bankBox(b,D3(k(u),0,cover+k(0.004)),D3(k(0.012),2*half-k(0.13),k(0.008)),P.accent,.metal) }
        for y in bulkheads(b) {
            bankBox(b,D3(k(0.005),y,cover+k(0.002)),D3(k(0.15),k(0.014),k(0.006)),P.accent,.metal)
            for u in [-0.095,0.105] { bankBox(b,D3(k(u),y,(top+shoulder)/2+k(0.004)),D3(k(0.022),k(0.014),shoulder-top-k(0.01)),P.accent,.metal) }
        }
        plateOrFiller(b,u:0.005)
    }

    /// Two overhead camshafts under a cover with a hump over each.
    mutating func twinCamCover(_ b: EngineBank) {
        let top = g.headTop, cover = g.coverTop, half = g.blockHalf
        let shoulder = cover-k(0.03), dip = cover-k(0.028)
        let outline = [D2(k(-0.13),top+k(0.008)),D2(k(0.14),top+k(0.008)),D2(k(0.14),shoulder),D2(k(0.12),cover),D2(k(0.045),cover),
                       D2(k(0.03),dip),D2(k(-0.02),dip),D2(k(-0.035),cover),D2(k(-0.11),cover),D2(k(-0.13),shoulder)]
        bankPrism(b,outline,-half+k(0.010),half-k(0.010),P.accent,.metal)
        gasket(b,-0.138,0.148)
        for y in bulkheads(b) {
            for u in [-0.072,0.082] { bankBox(b,D3(k(u),y,cover+k(0.002)),D3(k(0.07),k(0.014),k(0.006)),P.accent,.metal) }
        }
        for u in [-0.072,0.082] { bankBox(b,D3(k(u),0,cover+k(0.004)),D3(k(0.012),2*half-k(0.13),k(0.008)),P.accent,.metal) }
        plateOrFiller(b,u:0.005,at:dip)
    }

    /// Rocker cover over pushrod-worked valves, held down by a row of nuts.
    mutating func rockerCover(_ b: EngineBank) {
        let top = g.headTop, cover = g.coverTop, half = g.blockHalf
        let outline = [D2(k(-0.10),top+k(0.006)),D2(k(0.10),top+k(0.006)),D2(k(0.10),cover-k(0.015)),D2(k(0.085),cover),D2(k(-0.085),cover),D2(k(-0.10),cover-k(0.015))]
        bankPrism(b,outline,-half+k(0.012),half-k(0.012),P.accent,.metal)
        gasket(b,-0.108,0.108)
        for y in bulkheads(b).dropFirst().dropLast() {
            cylinder(b.point(0,y,cover),b.point(0,y,cover+k(0.012)),k(0.014),P.steel,.blackenedSteel,sides:6)
        }
        if b.index == 0 { cylinder(b.point(0,half*0.5,cover),b.point(0,half*0.5,cover+k(0.05)),k(0.025),P.dark,.blackenedSteel,sides:10) }
    }

    /// Sleeve valves: a low head with no valves in it, and the sleeves' drive shaft along the block.
    mutating func sleeveGear(_ b: EngineBank) {
        let top = g.headTop, cover = g.coverTop, half = g.blockHalf
        let outline = [D2(k(-0.09),top+k(0.005)),D2(k(0.10),top+k(0.005)),D2(k(0.10),cover-k(0.01)),D2(k(0.085),cover),D2(k(-0.075),cover),D2(k(-0.09),cover-k(0.01))]
        bankPrism(b,outline,-half+k(0.02),half-k(0.02),P.darkPaint,.metal)
        let w = g.deck*0.45, u = g.blockIn-k(0.03)
        cylinder(b.point(u,half,w),b.point(u,-half,w),k(0.03),blockPaint,.castArmor,sides:10)
        for y in b.cylinders { bankBox(b,D3(u+k(0.005),y,w),D3(k(0.07),k(0.09),k(0.10)),blockPaint,.castArmor) }
        headNuts(b)
    }

    /// Side valves: a flat head over valves in the block, with the valve chest covers on its flank and the water outlet on top.
    mutating func sideValveGear(_ b: EngineBank) {
        let deck = g.deck, top = g.headTop, half = g.blockHalf
        headNuts(b)
        for y in stride(from:0,to:b.cylinders.count,by:2).map({ b.cylinders[$0]-(b.cylinders.count > 1 ? g.pitch/2 : 0) }) {
            for (u,w) in [(g.blockOut+k(0.006),deck-k(0.15)),(g.blockIn-k(0.006),deck-k(0.15))] {
                bankBox(b,D3(u,y,w),D3(k(0.012),min(2*g.pitch,2*half)-k(0.04),k(0.09)),blockPaint,.metal)
            }
        }
        cylinder(b.point(0,half-k(0.06),top),b.point(0,half-k(0.06),top+k(0.05)),k(0.035),P.head,.castArmor,sides:10)
    }

    /// Rows of nuts on a plain head.
    mutating func headNuts(_ b: EngineBank) {
        let top = g.headTop
        for y in bulkheads(b) {
            for u in [-0.10,0.11] { cylinder(b.point(k(u),y,top),b.point(k(u),y,top+k(0.012)),k(0.013),P.steel,.blackenedSteel,sides:6) }
        }
    }

    mutating func gasket(_ b: EngineBank,_ u0: Double,_ u1: Double) {
        let top = g.headTop, half = g.blockHalf
        bankPrism(b,[D2(k(u0),top),D2(k(u1),top),D2(k(u1),top+k(0.010)),D2(k(u0),top+k(0.010))],-half+k(0.003),half-k(0.003),P.dark,.blackenedSteel)
    }

    mutating func plateOrFiller(_ b: EngineBank,u: Double,at w: Double? = nil) {
        let cover = w ?? g.coverTop
        if b.index == 0 { bankBox(b,D3(k(u),0,cover+k(0.009)),D3(k(0.06),min(k(0.24),g.blockHalf),k(0.004)),P.cream,.enamel) }
        else if b.index == 1 {
            let y = min(k(0.30),g.blockHalf*0.6)
            cylinder(b.point(k(u),y,cover),b.point(k(u),y,cover+k(0.03)),k(0.03),P.dark,.blackenedSteel,sides:10)
        }
    }

    // MARK: Air-cooled cylinders

    /// Separate finned barrels on the crankcase, each with its finned head and rocker box.
    mutating func airCylinders(_ b: EngineBank) {
        for y in b.cylinders { finnedCylinder(b,y,rockers:[0]) }
        guard e.effectiveValvetrain == .pushrod else { return }
        for y in b.cylinders {
            for dy in [-0.035,0.035] {
                pipe([b.point(k(-0.075),y+k(dy),g.barrelBase+k(0.01)),b.point(k(-0.092),y+k(dy),g.headTop-k(0.02))],k(0.011),P.steel,.bareSteel,sides:6)
            }
        }
    }

    /// One air-cooled barrel and head standing on a bank's axis at `y`. `rockers` places rocker boxes along the crank.
    mutating func finnedCylinder(_ b: EngineBank,_ y: Double,rockers: [Double]) {
        let deck = g.deck, top = g.headTop, cover = g.coverTop
        let base = e.arrangement == .radial ? g.radialCase-k(0.01) : g.barrelBase
        cylinder(b.point(0,y,base),b.point(0,y,deck),k(0.087),P.darkPaint,.metal,sides:12)
        let fins = max(1,Int(((deck-base-k(0.03))/k(0.03)).rounded(.down)))
        for f in 0..<fins {
            let w = base+k(0.025)+Double(f)*k(0.03)
            cylinder(b.point(0,y,w-k(0.0025)),b.point(0,y,w+k(0.0025)),k(0.104),P.darkPaint,.metal,sides:12)
        }
        bankBox(b,D3(0,y,(deck+top)/2),D3(k(0.22),k(0.18),top-deck),P.head,.castArmor)
        for f in 1...4 {
            let w = deck+Double(f)*(top-deck)/5
            bankBox(b,D3(0,y,w),D3(k(0.27),k(0.20),k(0.006)),P.head,.castArmor)
        }
        if cover > top+1e-6 {
            for dy in rockers {
                let size = rockers.count > 1 ? D3(k(0.11),k(0.075),cover-top) : D3(k(0.16),k(0.15),cover-top)
                bankBox(b,D3(0,y+dy,(top+cover)/2),size,P.accent,.metal)
            }
        }
    }

    // MARK: Radial cylinders

    /// One of a radial's cylinders: its barrel and head, pushrods from the cam ring, the intake pipe from the induction
    /// plenum and the exhaust stub to the collector ring.
    mutating func radialCylinder(_ b: EngineBank) {
        let y = b.cylinders[0], r = g.radialCase, deck = g.deck, top = g.headTop
        finnedCylinder(b,y,rockers:[-k(0.055),k(0.055)])
        for (dy,du) in [(-0.055,-0.02),(0.055,0.02)] {
            pipe([b.point(k(du),g.blockHalf-k(0.03),r*0.97),b.point(k(du),y+k(dy),top-k(0.01))],k(0.011),P.steel,.bareSteel,sides:6)
        }
        let port = b.point(0,y+k(0.10),deck+k(0.05))
        pipe(Self.fillet([b.point(0,g.blockHalf+k(0.02),r*0.88),b.point(0,g.blockHalf+k(0.02),deck-k(0.06)),port],k(0.05),3),k(0.026),P.alloy,.bareSteel,sides:8)
        let exhaust = b.point(0,y-k(0.10),deck+k(0.06))
        pipe([exhaust,b.point(0,-g.blockHalf-k(0.03),deck+k(0.10))],k(0.026),P.iron,.metal,sides:8)
        if e.isSpark {
            for dy in [-0.05,0.05] {
                let p = b.point(k(0.11),y+k(dy),deck+k(0.09))
                cylinder(p,p+b.out*k(0.03),k(0.01),P.cream,.enamel,sides:6)
                pipe([p+b.out*k(0.03),b.point(k(0.15),g.blockHalf+k(0.07),r+k(0.10))],k(0.005),P.dark,.rubber,sides:4,caps:false)
            }
        } else {
            let j = g.injector(b,y)
            cylinder(j.base,j.tip,k(0.013),P.steel,.bareSteel,sides:8)
        }
    }

    /// A radial's exhaust: stubs from every head into a ring round the flywheel end, and the pipe out of it.
    mutating func radialExhaust() {
        let ringR = g.deck+k(0.10), y = -g.blockHalf-k(0.03), n = max(16,4*e.perBank)
        let ring = (0..<n).map { i -> D3 in let a = 2 * Double.pi*Double(i)/Double(n); return D3(ringR*sin(a),y,ringR*cos(a)) }
        pipe(ring,k(0.045),P.iron,.metal,sides:8,closed:true)
        let outlet = g.radialExhaustOutlet
        pipe(Self.fillet([D3(0,y,ringR),D3(0,y,ringR+k(0.08)),outlet],k(0.05),3),k(0.05),P.iron,.metal,sides:10)
        if !e.aspiration.isTurbo {
            cylinder(outlet,outlet+D3(0,0,k(0.012)),k(0.07),P.steel,.blackenedSteel,sides:12)
        }
    }

    // MARK: Opposed-piston block

    /// The cylinder block between the two crank housings, girdled at each cylinder.
    mutating func opposedBlock(_ b: EngineBank) {
        let d = g.crankOffset, half = g.blockHalf
        bankPrism(b,[D2(k(-0.16),-0.6*d),D2(k(0.16),-0.6*d),D2(k(0.16),0.6*d),D2(k(-0.16),0.6*d)],-half,half,blockPaint,.castArmor)
        for y in bulkheads(b) {
            bankBox(b,D3(0,y,0),D3(k(0.35),k(0.022),0.9*d),blockPaint,.castArmor)
        }
        for y in b.cylinders {
            bankBox(b,D3(k(0.165),y,g.exhaustW),D3(k(0.012),k(0.12),k(0.07)),blockPaint,.castArmor)
        }
    }

    // MARK: Manifolds

    /// Exhaust manifold on the outside of the bank, rising at the flywheel end to its outlet or turbine.
    mutating func exhaustManifold(_ b: EngineBank) {
        let ez = g.exhaustW, half = g.blockHalf, ys = b.cylinders, shift = exhaustFace-k(0.15)
        for y in ys {
            bankBox(b,D3(k(0.170)+shift,y,ez),D3(k(0.012),k(0.086),k(0.064)),P.iron,.metal)
            cylinder(b.point(k(0.165)+shift,y,ez),b.point(k(0.198)+shift,y,ez),k(0.026),P.iron,.metal,sides:8)
        }
        for i in 0..<max(0,ys.count-1) {
            let y = (ys[i]+ys[i+1])/2
            cylinder(b.point(k(0.205)+shift,y-k(0.009),ez),b.point(k(0.205)+shift,y+k(0.009),ez),k(0.0415),P.iron,.metal,sides:10)
        }
        let outlet = g.exhaustOutlet(b)
        var path = [b.point(k(0.205)+shift,half-k(0.04),ez),b.point(k(0.205)+shift,-half+k(0.015),ez)]
        if e.arrangement == .opposedPiston {
            // Out past the rear gear case and round the exhaust-end crank housing.
            path += [b.point(k(0.26),-half-k(0.07),ez+k(0.05)),b.point(k(0.26),-half-k(0.10),g.opposedRearReach-k(0.04)),outlet]
        } else {
            path += [b.point(k(0.214)+shift,-half-k(0.065),max(ez,g.deck)+k(0.034)),b.point(k(0.22),-half-k(0.105),g.deck+k(0.17)),outlet]
        }
        pipe(Self.fillet(path,k(0.05)),k(0.036),P.iron,.metal,sides:10)
        if !e.aspiration.isTurbo {
            let dir = simd_normalize(outlet-path[path.count-2])
            cylinder(outlet-dir*k(0.004),outlet+dir*k(0.010),k(0.058),P.steel,.blackenedSteel,sides:12)
        }
    }

    /// Intake log on the inside of the bank, out at the flywheel end; a two-stroke breathes through an air box along its
    /// block instead, which its scavenge blower fills.
    mutating func intakeManifold(_ b: EngineBank) {
        let iz = g.intakeW, half = g.blockHalf, end = g.intakeEnd(b)
        if e.isTwoStroke {
            let face = intakeFace
            bankBox(b,D3(face-k(0.045),0,iz),D3(k(0.09),2*half-k(0.06),k(0.12)),blockPaint,.castArmor)
            for y in [half-k(0.05),-half+k(0.05)] { bankBox(b,D3(face-k(0.045),y,iz),D3(k(0.10),k(0.014),k(0.13)),blockPaint,.castArmor) }
            return
        }
        for y in b.cylinders {
            let from = g.intakeW > g.deck ? b.point(intakeFace-k(0.012),y,g.deck+k(0.048)) : b.point(intakeFace-k(0.004),y,iz)
            cylinder(from,b.point(k(-0.182),y,iz),k(0.024),blockPaint,.castArmor,sides:8)
        }
        let path = [b.point(k(-0.19),half-k(0.035),iz),b.point(k(-0.19),-half+k(0.015),iz),b.point(k(-0.19),-half-k(0.055),max(iz,g.deck)+k(0.03)),end]
        pipe(Self.fillet(path,k(0.05)),k(0.033),blockPaint,.castArmor,sides:10)
    }

    // MARK: Fuel and ignition at the cylinders

    /// The ignition conduit along a bank, front end first, carrying the plug leads back to the magnetos.
    func ignitionConduit(_ b: EngineBank) -> (front: D3, rear: D3) {
        let half = g.blockHalf, top = g.headTop
        if e.arrangement == .opposedPiston { return (b.point(k(-0.215),half+k(0.05),0),b.point(k(-0.215),-half+k(0.03),0)) }
        let high = e.effectiveValvetrain?.hasHeadValves == true || e.isAirCooled
        let u = high ? k(-0.165) : k(-0.09), w = high ? top-k(0.005) : top+k(0.025)
        return (b.point(u,half+k(0.05),w),b.point(u,-half+k(0.03),w))
    }

    mutating func fuelAndIgnition(_ b: EngineBank) {
        let top = g.headTop, half = g.blockHalf
        if e.isSpark {
            // Spark plugs on the intake side, their leads to a conduit along the bank that runs forward to the magnetos.
            let high = e.effectiveValvetrain?.hasHeadValves == true || e.isAirCooled
            let conduit = ignitionConduit(b)
            for y in b.cylinders {
                let plug: (D3,D3)
                if e.arrangement == .opposedPiston { plug = (b.point(k(-0.16),y,-k(0.04)),b.point(k(-0.19),y,-k(0.04))) }
                else if high { plug = (b.point(k(-0.128),y,top-k(0.03)),b.point(k(-0.150),y,top-k(0.01))) }
                else { plug = (b.point(k(-0.03),y,top),b.point(k(-0.03),y,top+k(0.03))) }
                cylinder(plug.0,plug.1,k(0.01),P.cream,.enamel,sides:6)
                var to = conduit.front; to.y = y
                pipe([plug.1,to],k(0.004),P.dark,.rubber,sides:4,caps:false)
            }
            pipe([conduit.front,conduit.rear],k(0.012),P.brass,.metal,sides:6)
            return
        }
        if !g.hasInjectionPump {
            // Unit injectors under the rocker cover, fed from a rail along the head.
            let rail = [b.point(k(-0.16),half+k(0.03),top+k(0.01)),b.point(k(-0.16),-half+k(0.02),top+k(0.01))]
            pipe(rail,k(0.009),P.steel,.bareSteel,sides:6)
            for y in b.cylinders { cylinder(b.point(k(-0.16),y,top+k(0.01)),b.point(k(-0.12),y,top+k(0.01)),k(0.006),P.steel,.bareSteel,sides:6) }
            return
        }
        let prechamber = e.combustion == .prechamber && e.effectiveValvetrain?.hasHeadValves == true && e.arrangement != .opposedPiston
        for y in b.cylinders {
            if prechamber {
                cylinder(b.point(k(-0.139),y,top-k(0.06)),b.point(k(-0.165),y,top-k(0.06)),k(0.022),P.head,.castArmor,sides:10)
                cylinder(b.point(k(-0.165),y,top-k(0.06)),b.point(k(-0.178),y,top-k(0.06)),k(0.007),P.copper,.polishedSteel,sides:6)
            } else {
                let j = g.injector(b,y)
                cylinder(j.base,j.tip,k(0.013),P.steel,.bareSteel,sides:8)
                cylinder(j.tip,j.tip+simd_normalize(j.tip-j.base)*k(0.012),k(0.0065),P.copper,.polishedSteel,sides:6)
            }
        }
        if prechamber && b.cylinders.count > 1 {
            pipe([b.point(k(-0.18),b.cylinders[0]+k(0.03),top-k(0.06)),b.point(k(-0.18),b.cylinders[b.cylinders.count-1]-k(0.03),top-k(0.06))],k(0.006),P.copper,.polishedSteel,sides:4)
        }
    }
}
