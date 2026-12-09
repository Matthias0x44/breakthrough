import Foundation
import simd
import BTCore

// What feeds the cylinders: the injection pump and its lines, carburettors, magnetos and their harness, air cleaners,
// the geared blower, turbochargers, the intercooler, a two-stroke's Roots blower, and an air-cooled engine's fans.

extension EngineAssetBuilder {

    // MARK: Injection

    /// Where a cylinder's fuel line lands: its injector, or for petrol injection a nozzle on its intake runner.
    func fuelInlet(_ b: EngineBank,_ y: Double) -> D3 {
        if e.isSpark {
            if e.arrangement == .radial { return b.point(k(0.03),y+k(0.09),g.deck+k(0.06)) }
            return b.point(k(-0.17),y,g.intakeW+k(0.055))
        }
        return g.injector(b,y).inlet
    }

    mutating func injectionPump() {
        if e.isSpark { petrolNozzles() }
        if e.arrangement == .radial { radialInjectionPump(); return }
        let f = g.pumpFrame
        var targets: [(y: Double, end: D3)] = []
        for b in g.banks { for y in b.cylinders { targets.append((y,fuelInlet(b,y))) } }
        targets.sort { $0.y > $1.y }
        let n = targets.count
        // One outlet per cylinder along the pump's top, front first, as close as the original's 73 mm when there is room.
        let front = min(k(0.55),g.blockHalf-k(0.065)), first = front-k(0.045)
        let spacing = n > 1 ? min(k(0.073),max(k(0.03),(first+g.blockHalf-k(0.15))/Double(n-1))) : k(0.073)
        let rear = first-Double(max(0,n-1))*spacing-k(0.042)
        let body = [D2(k(-0.044),k(-0.068)),D2(k(0.044),k(-0.068)),D2(k(0.062),k(-0.040)),D2(k(0.062),k(0.068)),D2(k(-0.062),k(0.068)),D2(k(-0.062),k(-0.040))]
        prism(body,rear,front,P.head,.castArmor) { p,y in f.point(p.x,y,p.y) }
        // Governor housing and drive at the flywheel end.
        frameBox(f,D3(0,rear-k(0.08),k(0.01)),D3(k(0.10),k(0.16),k(0.11)),P.darkPaint,.metal)
        lathe(f.point(0,rear-k(0.16),k(0.01)),D3(0,-1,0),[D2(k(0.045),0),D2(k(0.045),k(0.02)),D2(k(0.02),k(0.035)),D2(0,k(0.036))],P.darkPaint,.metal,sides:10)
        for (i,t) in targets.enumerated() {
            let y = first-Double(i)*spacing
            frameBox(f,D3(0,y,k(0.078)),D3(k(0.018),k(0.018),k(0.02)),P.steel,.bareSteel)
            let start = f.point(0,y,k(0.088)), rel = t.end-f.origin
            let side = simd_dot(rel,f.across) >= 0 ? 1.0 : -1.0
            let pts = [start,start+f.up*k(0.06),f.point(side*k(0.045),(y+t.y)/2,simd_dot(rel,f.up)+k(0.03)),t.end-f.across*side*k(0.02)+f.up*k(0.022),t.end]
            pipe(Self.fillet(pts,k(0.03),2),k(0.0045),P.copper,.polishedSteel,sides:4,caps:false)
        }
    }

    /// Petrol injection sprays into each intake runner.
    mutating func petrolNozzles() {
        for b in g.banks {
            for y in b.cylinders {
                let tip = fuelInlet(b,y), axis = e.arrangement == .radial ? D3(0,1,0) : b.axis
                cylinder(tip-axis*k(0.035),tip,k(0.01),P.steel,.bareSteel,sides:6)
            }
        }
    }

    /// A radial's pump: one element per cylinder round a cam ring on the accessory case, each with its own line.
    mutating func radialInjectionPump() {
        let r = g.radialCase, ye = g.blockHalf+k(0.24), ring = 0.72*r
        cylinder(D3(0,ye-k(0.035),0),D3(0,ye+k(0.035),0),ring+k(0.008),P.head,.castArmor,sides:max(12,2*e.perBank))
        for b in g.banks {
            let y = b.cylinders[0]
            bankBox(b,D3(0,ye,ring+k(0.035)),D3(k(0.05),k(0.05),k(0.06)),P.head,.castArmor)
            let start = b.point(0,ye,ring+k(0.065)), end = fuelInlet(b,y)
            let pts = [start,b.point(k(-0.06),ye-k(0.02),g.deck-k(0.10)),b.point(k(-0.15),y+k(0.06),g.headTop-k(0.01)),end]
            pipe(Self.fillet(pts,k(0.04),2),k(0.0045),P.copper,.polishedSteel,sides:4,caps:false)
        }
    }

    // MARK: Ignition

    /// Where the two magnetos stand on the timing case's face, high up either side; none on a compression-ignition engine.
    func magnetoMounts() -> [D3] {
        guard e.isSpark && e.arrangement != .radial else { return [] }
        if e.arrangement == .opposedPiston {
            let b = g.banks[0]
            return [1.0,-1.0].map { b.point(k(-0.15),g.caseFront,$0*0.35*g.crankOffset) }
        }
        let top = max(c(0.165),camDrives().map { $0.0.y+$0.1 }.max() ?? 0)
        return [1.0,-1.0].map { D3($0*k(0.20),g.caseFront,top-k(0.07)) }
    }

    /// Dual magnetos geared off the timing case, and the harness to every bank's conduit.
    mutating func ignition() {
        if e.arrangement == .radial { radialIgnition(); return }
        let mags = magnetoMounts().map { ($0,D3(0,1,0)) }
        for (p,axis) in mags { magneto(p,axis) }
        let caseTop = mags.map(\.0.z).max() ?? 0
        for (i,b) in g.banks.enumerated() {
            let (p,axis) = mags[i%mags.count], tip = p+axis*k(0.18)
            var meet = ignitionConduit(b).front; meet.y = g.blockHalf-k(0.10)
            let over = max(caseTop,meet.z)+k(0.10)
            let pts = [tip,tip+D3(0,0,k(0.06)),D3((tip.x+meet.x)/2,g.caseFront,over),D3(meet.x,meet.y,over),meet]
            pipe(Self.fillet(pts,k(0.04),2),k(0.009),P.dark,.rubber,sides:6,caps:false)
        }
    }

    /// A magneto standing out from its gear case along `axis`, with its distributor cap.
    mutating func magneto(_ p: D3,_ axis: D3) {
        cylinder(p,p+axis*k(0.02),k(0.06),P.darkPaint,.metal,sides:12)
        cylinder(p+axis*k(0.02),p+axis*k(0.15),k(0.05),P.dark,.enamel,sides:12)
        lathe(p+axis*k(0.15),axis,[D2(k(0.05),0),D2(k(0.04),k(0.025)),D2(0,k(0.03))],P.cream,.enamel,sides:12)
    }

    /// A radial's magnetos on its accessory cover, feeding the harness ring in front of the cylinders.
    mutating func radialIgnition() {
        let r = g.radialCase, y = g.blockHalf+k(0.07), ringR = (k(0.15)*k(0.15)+(r+k(0.10))*(r+k(0.10))).squareRoot()
        let n = max(18,4*e.perBank)
        pipe((0..<n).map { i -> D3 in let a = 2 * Double.pi*Double(i)/Double(n); return D3(ringR*sin(a),y,ringR*cos(a)) },k(0.012),P.brass,.metal,sides:6,closed:true)
        for p in [D3(0.45*r,g.caseFront,0.45*r),D3(-0.42*r,g.caseFront,-0.30*r)] {
            magneto(p,D3(0,1,0))
            let out = simd_normalize(D3(p.x,0,p.z)), tip = p+D3(0,k(0.18),0)
            let pts = [tip,tip+out*k(0.06),D3(0,g.caseFront+k(0.04),0)+out*(0.72*r+k(0.06)),D3(0,y+k(0.08),0)+out*(0.72*r+k(0.06)),D3(0,y,0)+out*ringR]
            pipe(Self.fillet(pts,k(0.04),2),k(0.009),P.dark,.rubber,sides:6,caps:false)
        }
    }

    // MARK: Carburettors and air cleaners

    /// A carburettor whose throat runs from the engine side `a` to the air side `b`, its float bowl hanging beside it.
    mutating func carburettorBody(_ a: D3,_ b: D3) {
        let axis = simd_normalize(b-a), mid = (a+b)/2
        cylinder(a,b,k(0.05),P.alloy,.bareSteel,sides:12)
        let side = simd_normalize(abs(axis.z) > 0.9 ? D3(1,0,0) : simd_cross(axis,D3(0,0,1)))
        let up = simd_normalize(simd_cross(side,axis))
        orientedBox(centre:mid,axes:(axis,side,up),half:D3(simd_distance(a,b)*0.35,k(0.06),k(0.055)),P.alloy,.bareSteel)
        let bowl = mid+side*k(0.08)-D3(0,0,k(0.02))
        cylinder(bowl+D3(0,0,k(0.04)),bowl-D3(0,0,k(0.05)),k(0.035),P.alloy,.bareSteel,sides:10)
        cylinder(mid-side*k(0.06),mid-side*k(0.10),k(0.008),P.steel,.blackenedSteel,sides:6)
    }

    /// An oil-bath canister standing along `axis`, its lid away from the engine: the original's air cleaner.
    mutating func canister(_ p: D3,_ axis: D3) {
        cylinder(p-axis*k(0.08),p+axis*k(0.07),k(0.09),P.darkPaint,.metal,sides:14)
        lathe(p+axis*k(0.07),axis,[D2(k(0.095),0),D2(k(0.095),k(0.012)),D2(k(0.05),k(0.03)),D2(k(0.02),k(0.034)),D2(0,k(0.034))],P.darkPaint,.metal,sides:14)
        cylinder(p+axis*k(0.104),p+axis*k(0.122),k(0.012),P.steel,.blackenedSteel,sides:6)
    }

    /// The throat of the i-th carburettor, engine side first, matching where its air cleaner sits.
    func carburettorThroat(_ i: Int) -> (D3,D3) {
        if let t = g.turboBanks.indices.contains(i) ? g.turboBanks[i] : nil {
            let inlet = compressorInlet(t), across = g.turboAcross(t)
            return (inlet,inlet-across*k(0.11))
        }
        if g.hasRoots { let r = rootsInlet; return (r.point,r.point+r.axis*k(0.11)) }
        if e.arrangement == .radial { let a = radialAirEntry; return (a,a-D3(0,0,k(0.11))) }
        if g.hasBlower { let s = blowerAir; return (s.carb,s.carb+D3(0,0,k(0.11))) }
        let b = g.banks[i], end = g.intakeEnd(b)
        return (end,g.airCleaner(b)-D3(0,0,k(0.08)))
    }

    mutating func carburettor(_ i: Int) {
        let (a,b) = carburettorThroat(i)
        carburettorBody(a,b)
    }

    mutating func airCleaner(_ i: Int) {
        let carb = g.carburetted ? k(0.11) : 0
        if g.turboBanks.indices.contains(i) {
            // A drum filter on the compressor's eye.
            let t = g.turboBanks[i], across = g.turboAcross(t), start = compressorInlet(t)-across*carb
            cylinder(start,start-across*k(0.02),k(0.05),P.dark,.rubber,sides:10)
            cylinder(start-across*k(0.02),start-across*k(0.15),k(0.085),P.darkPaint,.metal,sides:14)
            lathe(start-across*k(0.15),-across,[D2(k(0.088),0),D2(k(0.06),k(0.02)),D2(0,k(0.025))],P.darkPaint,.metal,sides:14)
            return
        }
        if g.hasRoots {
            let r = rootsInlet
            canister(r.point+r.axis*(carb+k(0.085)),r.axis)
            return
        }
        if e.arrangement == .radial {
            let entry = radialAirEntry, low = entry-D3(0,0,carb), side = D3(0.72*g.radialCase+k(0.16),0,0)
            let p = D3(side.x,entry.y,low.z+k(0.02))
            canister(p,D3(0,0,1))
            pipe(Self.fillet([low,low-D3(0,0,k(0.05)),D3(p.x-k(0.12),entry.y,low.z-k(0.05)),p-D3(k(0.06),0,k(0.06)),p-D3(0,0,k(0.06))],k(0.04),2),k(0.035),P.darkPaint,.metal,sides:10)
            return
        }
        if g.hasBlower {
            let s = blowerAir
            canister(s.cleaner,D3(0,0,1))
            let from = s.carb
            let eye = s.eye
            pipe(Self.fillet([from,from-D3(0,0,k(0.05)),D3(eye.x+s.side*k(0.08),eye.y-k(0.06),eye.z),D3(eye.x,eye.y-k(0.06),eye.z),eye],k(0.04),2),k(0.035),P.alloy,.bareSteel,sides:10)
            return
        }
        canister(g.airCleaner(g.banks[i]),D3(0,0,1))
    }

    // MARK: Geared blower

    /// Where a blower's air comes in: the eye in its nose, a canister beside it, and the carburettor under the canister.
    var blowerAir: (eye: D3, cleaner: D3, carb: D3, side: Double) {
        let bl = g.blower, eye = bl.centre-D3(0,bl.length/2+k(0.09),0)
        let side = bl.centre.x < -0.02 ? -1.0 : 1.0
        let cleaner = D3(bl.centre.x+side*(bl.radius+k(0.11)),bl.centre.y-k(0.10),bl.centre.z+(g.carburetted ? k(0.04) : 0))
        return (eye,cleaner,cleaner-D3(0,0,k(0.08)+(g.carburetted ? k(0.11) : 0)),side)
    }

    /// A centrifugal blower over the flywheel housing, geared off the crank, feeding every bank; on a radial, the
    /// impeller's diffuser ring round the induction section.
    mutating func blower() {
        if e.arrangement == .radial { radialDiffuser(); return }
        let b = g.blower
        cylinder(b.centre-D3(0,b.length/2,0),b.centre+D3(0,b.length/2,0),b.radius,P.alloy,.bareSteel,sides:18)
        lathe(b.centre-D3(0,b.length/2,0),D3(0,-1,0),[D2(b.radius,0),D2(b.radius*0.7,k(0.03)),D2(k(0.05),k(0.05)),D2(k(0.05),k(0.09)),D2(0,k(0.09))],P.alloy,.bareSteel,sides:14)
        // The drive tower from the gear train up to the blower.
        let flat = D3(b.centre.x,0,b.centre.z), dist = simd_length(flat)
        let up = dist > 1e-6 ? flat/dist : D3(0,0,1), across = D3(up.z,0,-up.x)
        let f = EngineFrame(D3(0,0,0),across:across,up:up)
        let lo = c(0.30), hi = dist-b.radius-k(0.02)
        if hi > lo { frameBox(f,D3(0,-g.blockHalf-k(0.005),(lo+hi)/2),D3(k(0.12),k(0.05),hi-lo),blockPaint,.castArmor) }
        for bank in g.banks {
            let end = g.intakeEnd(bank), sx = simd_dot(end-b.centre,across) >= 0 ? 1.0 : -1.0
            let mid = b.centre+across*sx*(b.radius*0.9+k(0.03))
            pipe(Self.fillet([b.centre+across*sx*b.radius*0.6+up*k(0.02),mid,end],k(0.05)),k(0.035),P.alloy,.bareSteel,sides:10)
        }
    }

    /// Where a radial's air enters the induction section, from below.
    var radialAirEntry: D3 {
        let r = g.radialCase
        return g.hasBlower ? D3(0,g.blockHalf+k(0.16),-0.95*r-k(0.04)) : D3(0,g.blockHalf+k(0.21),-0.72*r)
    }

    mutating func radialDiffuser() {
        let r = g.radialCase, y0 = g.blockHalf+k(0.12), y1 = g.blockHalf+k(0.20)
        lathe(D3(0,y0,0),D3(0,1,0),[D2(0.72*r,0),D2(0.95*r,0),D2(0.95*r+k(0.02),k(0.02)),D2(0.95*r+k(0.02),y1-y0-k(0.02)),D2(0.95*r,y1-y0),D2(0.72*r,y1-y0)],
              P.alloy,.bareSteel,sides:max(16,2*e.perBank))
        let entry = radialAirEntry
        cylinder(entry+D3(0,0,k(0.06)),entry,k(0.05),P.alloy,.bareSteel,sides:10)
    }

    // MARK: Turbochargers

    func compressorInlet(_ b: EngineBank) -> D3 { g.turboCentre(b)-g.turboAcross(b)*k(0.17) }

    /// Where a compressor's charge goes: the intercooler, a two-stroke's Roots blower, or the bank's intake log.
    func chargeTarget(_ b: EngineBank) -> D3 {
        if g.hasRoots { return rootsInlet.point+rootsInlet.axis*k(0.02) }
        if e.arrangement == .radial { let r = g.radialCase; return D3(k(0.12),g.blockHalf+k(0.17),0.72*r+k(0.02)) }
        return g.intakeEnd(b)
    }

    /// One bank's turbocharger behind its block: the turbine on the exhaust, the compressor turned inboard.
    mutating func turbo(_ i: Int) {
        guard g.turboBanks.indices.contains(i) else { return }
        let b = g.turboBanks[i], p = g.turboCentre(b), across = g.turboAcross(b), R = g.turboRadius
        cylinder(p-across*k(0.05),p+across*k(0.05),R,P.iron,.metal,sides:16)
        cylinder(p-across*k(0.05),p-across*k(0.09),k(0.04),P.steel,.blackenedSteel,sides:10)
        cylinder(p-across*k(0.09),p-across*k(0.17),R*0.9,P.alloy,.bareSteel,sides:16)
        // Exhaust leaves upward from the turbine.
        cylinder(p+D3(0,0,R*0.7),p+D3(0,k(-0.02),R+k(0.10)),k(0.042),P.iron,.metal,sides:10)
        cylinder(p+D3(0,k(-0.02),R+k(0.10)),p+D3(0,k(-0.022),R+k(0.115)),k(0.06),P.steel,.blackenedSteel,sides:12)
        let compressor = p-across*k(0.13), s = across.x >= 0 ? 1.0 : -1.0
        let target = chargeTarget(b)
        if e.arrangement == .opposedPiston {
            // Out round the intake side, clear of the crank housing, then down to the intercooler on the blower's inlet,
            // or to the inlet itself.
            let start = compressor+D3(0,0,R*0.8), round = b.point(k(-0.60),compressor.y,g.opposedRearReach)
            var path = [start,round]
            if e.aspiration == .intercooled {
                let inlet = b.point(k(-0.59),g.intercooler.min.y+k(0.06),-0.30*g.crankOffset+k(0.20))
                path += [inlet+b.axis*k(0.08),inlet]
            } else {
                let r = rootsInlet
                path += [target+r.axis*k(0.12),target]
            }
            pipe(Self.fillet(path,k(0.05)),k(0.032),P.alloy,.bareSteel,sides:10)
        } else if e.aspiration == .intercooled {
            let ic = g.intercooler
            let inlet = D3(s > 0 ? ic.max.x-k(0.04) : ic.min.x+k(0.04),ic.min.y+k(0.04),ic.min.z+k(0.02))
            pipe(Self.fillet([compressor+D3(0,0,R*0.8),compressor+D3(-s*k(0.02),k(0.04),R+k(0.06)),inlet],k(0.05)),k(0.032),P.alloy,.bareSteel,sides:10)
            let outlet = D3(s > 0 ? ic.max.x-k(0.05) : ic.min.x+k(0.05),ic.min.y+k(0.18),ic.min.z+k(0.01))
            pipe(Self.fillet([outlet,outlet-D3(0,0,k(0.06)),target+D3(0,k(0.02),k(0.04)),target],k(0.04)),k(0.03),P.alloy,.bareSteel,sides:10)
        } else if e.arrangement == .radial {
            let over = g.coverTop+k(0.10)
            let pts = [compressor+D3(0,0,R*0.8),D3(target.x,p.y+k(0.05),over),D3(target.x,target.y,over),target]
            pipe(Self.fillet(pts,k(0.06)),k(0.032),P.alloy,.bareSteel,sides:10)
        } else {
            pipe(Self.fillet([compressor+D3(0,0,R*0.8),compressor+D3(-s*k(0.03),k(0.03),R+k(0.02)),target],k(0.05)),k(0.032),P.alloy,.bareSteel,sides:10)
        }
    }

    /// The charge-air cooler over the engine, with its fins.
    mutating func intercooler() {
        let ic = g.intercooler
        box(ic.min,ic.max-D3(0,0,k(0.03)),P.alloy,.bareSteel)
        box(D3(ic.min.x,ic.min.y,ic.max.z-k(0.03)),ic.max,P.darkPaint,.metal)
        let fins = max(3,Int(((ic.max.y-ic.min.y)/k(0.085)).rounded()))
        for n in 0..<fins {
            let y = ic.min.y+(ic.max.y-ic.min.y)*(Double(n)+0.5)/Double(fins)
            box(centre:D3((ic.min.x+ic.max.x)/2,y,ic.max.z+k(0.006)),size:D3(ic.max.x-ic.min.x-k(0.03),k(0.012),k(0.012)),P.darkPaint,.metal)
        }
    }

    // MARK: Roots blower

    /// A two-stroke's Roots blower: lying in a vee or on a flat, standing beside an inline or opposed-piston block.
    var rootsFrame: EngineFrame {
        let b = g.banks[0]
        switch e.arrangement {
        case .vee, .x, .broadArrow, .flat:
            let f = g.pumpFrame
            return g.hasInjectionPump ? EngineFrame(f.origin+f.up*k(0.20),across:f.across,up:f.up) : f
        case .opposedPiston:
            return EngineFrame(b.point(k(-0.38),0,-0.30*g.crankOffset),across:-b.out,up:b.axis)
        default:
            return EngineFrame(b.point(k(-0.35),0,0.45*g.deck),across:-b.out,up:b.axis)
        }
    }
    /// Lying down (rotors side by side) in a vee or on a flat; standing (one above the other) beside a block.
    var rootsLies: Bool { [.vee,.x,.broadArrow,.flat].contains(e.arrangement) }
    var rootsSpan: (rear: Double, front: Double) {
        let half = g.blockHalf
        return (-0.62*half,max(-0.62*half+k(0.30),0.72*half))
    }
    var rootsInlet: (point: D3, axis: D3) {
        let f = rootsFrame, y = (rootsSpan.rear+rootsSpan.front)/2
        return rootsLies ? (f.point(0,y,k(0.075)),f.up) : (f.point(k(0.12),y,0),f.across)
    }

    mutating func scavengeBlower() {
        let f = rootsFrame, span = rootsSpan, lies = rootsLies
        let lobes = lies ? [D2(k(-0.045),0),D2(k(0.045),0)] : [D2(0,k(-0.045)),D2(0,k(0.045))]
        let section = Self.convexHull(lobes.flatMap { Self.circle($0,k(0.07),16) })
        prism(section,span.rear,span.front,P.alloy,.bareSteel) { p,y in f.point(p.x,y,p.y) }
        // End plates, ribs along the housing, and the gear case on its drive end.
        let plate = section.map { $0*1.12 }
        for (y0,y1) in [(span.rear-k(0.02),span.rear),(span.front,span.front+k(0.02))] {
            prism(plate,y0,y1,P.alloy,.bareSteel) { p,y in f.point(p.x,y,p.y) }
        }
        prism(plate,span.rear-k(0.09),span.rear-k(0.02),blockPaint,.castArmor) { p,y in f.point(p.x,y,p.y) }
        let n = max(2,Int(((span.front-span.rear)/k(0.12)).rounded()))
        for j in 1..<n {
            let y = span.rear+(span.front-span.rear)*Double(j)/Double(n)
            prism(section.map { $0*1.05 },y-k(0.006),y+k(0.006),P.alloy,.bareSteel) { p,y in f.point(p.x,y,p.y) }
        }
        // Inlet flange, and ducts down into each bank's air box.
        let inlet = rootsInlet
        cylinder(inlet.point-inlet.axis*k(0.02),inlet.point+inlet.axis*k(0.02),k(0.065),P.alloy,.bareSteel,sides:12)
        let mid = (span.rear+span.front)/2
        for b in g.banks {
            let box = b.point(intakeFace-k(0.045),0,g.intakeW)
            for dy in [-0.25,0.25] {
                let y = mid+dy*(span.front-span.rear)
                let target = D3(box.x,y,box.z), from = f.point(0,y,0)
                let dir = simd_normalize(D3(target.x-from.x,0,target.z-from.z))
                pipe([from+dir*k(0.08),target-dir*k(0.04)],k(0.04),P.alloy,.bareSteel,sides:8)
            }
        }
    }

    // MARK: Cooling fans

    mutating func coolingFan() {
        switch e.arrangement {
        case .radial: radialFan()
        case .inline, .opposedPiston: frontFan()
        default: topFans()
        }
    }

    /// One axial fan: a hub, its blades, and the ring it runs in, turning about `axis`.
    mutating func fan(_ centre: D3,_ axis: D3,radius: Double,hub: Double,depth: Double) {
        let (u,w) = Self.frame(axis)
        lathe(centre-axis*(depth/2),axis,[D2(radius+k(0.02),0),D2(radius+k(0.03),0),D2(radius+k(0.03),depth),D2(radius+k(0.02),depth)],P.darkPaint,.metal,sides:28)
        cylinder(centre-axis*(depth*0.4),centre+axis*(depth*0.4),hub,P.darkPaint,.metal,sides:14)
        let blades = 9
        for n in 0..<blades {
            let a = 2 * Double.pi*Double(n)/Double(blades)
            let d = cos(a)*u+sin(a)*w, t = simd_normalize(simd_cross(axis,d))
            let twist = simd_normalize(t*cos(0.5)+axis*sin(0.5))
            orientedBox(centre:centre+d*((radius+hub)/2),axes:(d,twist,simd_normalize(simd_cross(d,twist))),half:D3((radius-hub)/2,k(0.045),k(0.005)),P.darkPaint,.metal)
        }
    }

    /// Fans on top of a vee or flat, blowing down through the cylinders, driven by shaft from the timing case.
    mutating func topFans() {
        var top = g.upperBanks.flatMap { b in [k(-0.15),k(0.15)].map { b.point($0,0,g.coverTop).z } }.max() ?? k(0.26)
        if e.arrangement == .flat { top = max(k(0.26),g.hasInjectionPump ? g.pumpFrame.origin.z+k(0.16) : 0) }
        if g.hasRoots && rootsLies { top = max(top,rootsInlet.point.z+(g.turboBanks.isEmpty ? k(0.24) : k(0.08))) }
        if g.hasBlower { top = max(top,g.blower.centre.z+g.blower.radius+k(0.02)) }
        if e.aspiration == .intercooled { top = max(top,g.intercooler.max.z+k(0.02)) }
        let deck = top+k(0.04), count = e.perBank >= 4 ? 2 : 1
        let radius = min(k(0.40),max(k(0.18),g.blockHalf/Double(count)-k(0.02)))
        let ys: [Double] = count == 2 ? [g.blockHalf/2,-g.blockHalf/2] : [0]
        let width = max(radius+k(0.04),g.upperBanks.map { abs($0.point(k(0.15),0,g.coverTop).x) }.max() ?? radius)
        box(D3(-width,-g.blockHalf,deck-k(0.012)),D3(width,g.blockHalf,deck),P.darkPaint,.paintedSteel)
        // End plates close the plenum under the deck fore and aft, down to the heads (or the top of a flat's crankcase).
        let low = e.arrangement == .flat ? -g.blockIn : (g.upperBanks.map { $0.point(k(0.15),0,g.headTop).z }.min() ?? deck-k(0.10))
        for y in [g.blockHalf-k(0.006),-g.blockHalf+k(0.006)] {
            box(D3(-width,y-k(0.006),min(low,deck-k(0.06))),D3(width,y+k(0.006),deck-k(0.012)),P.darkPaint,.paintedSteel)
        }
        for y in ys { fan(D3(0,y,deck+k(0.06)),D3(0,0,1),radius:radius,hub:k(0.07),depth:k(0.10)) }
        // Bevel box between the fans and its shaft from the timing case.
        box(centre:D3(0,0,deck+k(0.05)),size:D3(k(0.12),k(0.14),k(0.09)),blockPaint,.castArmor)
        let start = D3(0,g.caseFront-k(0.03),max(c(0.165),camDrives().map { $0.0.y+$0.1 }.max() ?? 0)-k(0.03))
        pipe(Self.fillet([start,D3(0,g.blockHalf,deck+k(0.02)),D3(0,k(0.07),deck+k(0.02))],k(0.05)),k(0.022),P.steel,.blackenedSteel,sides:8)
    }

    /// A fan in a scroll ahead of an inline block, blowing back along its cylinders under a shroud.
    mutating func frontFan() {
        let b = g.banks[0], w = e.arrangement == .opposedPiston ? 0 : 0.70*g.deck
        let radius = k(0.25), centre = b.point(0,g.front+k(0.08),w)
        fan(centre,D3(0,1,0),radius:radius,hub:k(0.07),depth:k(0.12))
        lathe(centre-D3(0,k(0.06),0),D3(0,-1,0),[D2(radius+k(0.03),0),D2(radius+k(0.03),k(0.03)),D2(k(0.08),k(0.06)),D2(0,k(0.06))],P.darkPaint,.paintedSteel,sides:28)
        // Belt from the crank pulley.
        let crank = D3(0,g.front+k(0.02),0)
        if e.arrangement != .opposedPiston { pipe([crank,centre-D3(0,k(0.06),0)],k(0.03),P.rubber,.rubber,sides:6) }
        if e.arrangement == .inline {
            bankBox(b,D3(0,0,g.coverTop+k(0.025)),D3(k(0.34),2*g.blockHalf,k(0.012)),P.darkPaint,.paintedSteel)
            bankBox(b,D3(0,g.blockHalf+(g.front-g.blockHalf)/2+k(0.02),(w+radius+g.coverTop+k(0.03))/2),
                    D3(k(0.34),g.front-g.blockHalf+k(0.04),max(k(0.02),g.coverTop+k(0.03)-(w+radius)+k(0.04))),P.darkPaint,.paintedSteel)
        }
    }

    /// A radial's fan behind its cylinders, drawing air through the fins.
    mutating func radialFan() {
        let r = g.radialCase, y = -g.blockHalf-k(0.03)
        fan(D3(0,y,0),D3(0,-1,0),radius:g.deck-k(0.03),hub:0.98*r,depth:k(0.03))
    }
}
