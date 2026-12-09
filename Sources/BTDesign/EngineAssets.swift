import Foundation
import simd
import BTCore

// The engine's modular assets, modelled at workshop detail in engine space. Each `EnginePart` is one asset: the crankcase,
// a bank of cylinders (a radial's cylinder), the timing case, the flywheel housing, the starter, the generator, the fuel and
// ignition systems, whatever air supply and cooling the design asks for, and the bearers it stands on. The V12's parts follow
// the original Breakthrough asset (Tools/Blender/V12Engine/build_v12_engine.py in Breakthrough Swift); every other
// arrangement reuses those parts round its own banks. This file holds the structure; the banks, supply and turbine assets
// are in the files beside it.

/// Pigments before the shader's gamma. The cam covers carry the original's accent red.
public enum EnginePaint {
    public static let paint = V3(0.34,0.37,0.29), ironPaint = V3(0.27,0.28,0.27), darkPaint = V3(0.17,0.18,0.16)
    public static let head = V3(0.50,0.51,0.48), accent = V3(0.66,0.21,0.09), cream = V3(0.86,0.80,0.64)
    public static let steel = V3(0.52,0.53,0.51), machined = V3(0.78,0.78,0.74), alloy = V3(0.70,0.69,0.65)
    public static let iron = V3(0.42,0.31,0.24), rubber = V3(0.08,0.08,0.08), copper = V3(0.80,0.47,0.29), dark = V3(0.12,0.12,0.115)
    public static let heatBlue = V3(0.36,0.38,0.44), brass = V3(0.72,0.55,0.28)
}

struct EngineAssetBuilder: MeshKit {
    typealias P = EnginePaint
    var mesh = Mesh()
    let g: EngineGeometry
    var e: Engine { g.engine }
    /// Where the unit being built sits: a twin's engines stand side by side.
    var shift = D3(0,0,0)
    /// +1 puts the starter on the right of the flywheel; a twin's engines each carry theirs on the outside.
    var starterSide = 1.0
    /// The hull floor under the crank, for the bearers.
    var floorZ = -0.4
    /// A twin's crank centres, for the gear case that joins them.
    var unitCentres: [Double] = []

    init(_ g: EngineGeometry) { self.g = g }
    func v(_ p: D3) -> V3 { V3(Float(p.x+shift.x),Float(p.y+shift.y),Float(p.z+shift.z)) }
    func k(_ x: Double) -> Double { x*g.kb }
    func c(_ x: Double) -> Double { x*g.kc }
    var blockPaint: V3 { e.block == .castIron ? P.ironPaint : P.paint }

    /// Outline in a bank's (u, w), swept along the crank.
    mutating func bankPrism(_ b: EngineBank,_ outline: [D2],_ y0: Double,_ y1: Double,_ col: V3,_ s: Surface) {
        prism(outline,y0,y1,col,s) { p,y in b.point(p.x,y,p.y) }
    }
    /// A box aligned with a bank: centre and size in (u, y, w).
    mutating func bankBox(_ b: EngineBank,_ centre: D3,_ size: D3,_ col: V3,_ s: Surface) {
        let h = size/2
        bankPrism(b,[D2(centre.x-h.x,centre.z-h.z),D2(centre.x+h.x,centre.z-h.z),D2(centre.x+h.x,centre.z+h.z),D2(centre.x-h.x,centre.z+h.z)],
                  centre.y-h.y,centre.y+h.y,col,s)
    }
    /// A box in a frame: centre and size in (across, y, up).
    mutating func frameBox(_ f: EngineFrame,_ centre: D3,_ size: D3,_ col: V3,_ s: Surface) {
        let h = size/2
        prism([D2(centre.x-h.x,centre.z-h.z),D2(centre.x+h.x,centre.z-h.z),D2(centre.x+h.x,centre.z+h.z),D2(centre.x-h.x,centre.z+h.z)],
              centre.y-h.y,centre.y+h.y,col,s) { p,y in f.point(p.x,y,p.y) }
    }

    mutating func build(_ part: EnginePart) {
        switch part {
        case .crankcase: crankcase()
        case .bank(let i): bank(g.banks[i])
        case .exhaustCollector: radialExhaust()
        case .frontCase: frontCase()
        case .flywheel: flywheel()
        case .starter: starter()
        case .generator: generator()
        case .oilFilter: oilFilter()
        case .mounts: mounts()
        case .transferCase: transferCase()
        case .injectionPump: injectionPump()
        case .carburettor(let i): carburettor(i)
        case .ignition: ignition()
        case .airCleaner(let i): airCleaner(i)
        case .blower: blower()
        case .turbo(let i): turbo(i)
        case .intercooler: intercooler()
        case .scavengeBlower: scavengeBlower()
        case .coolingFan: coolingFan()
        case .turbineIntake: turbineIntake()
        case .compressor: turbineCompressor()
        case .combustor: turbineCombustor()
        case .powerTurbine: powerTurbine()
        case .recuperator: recuperator()
        case .reductionGear: reductionGear()
        case .turbineExhaust: turbineExhaust()
        case .accessoryGear: turbineAccessories()
        }
    }

    // MARK: - Crankcase

    /// The crankcase seen end on, with each bank's block (or each air-cooled barrel's pad) cast on: traced round the crank,
    /// so the vee between the banks stays open down to where their inner walls meet.
    func crankcaseOutline() -> [D2] {
        let reach = g.engine.isAirCooled ? g.barrelBase : g.deck
        func exit(_ d: D2) -> Double {
            var t = Double.infinity
            if abs(d.x) > 1e-9 { t = g.crankcaseHalf/abs(d.x) }
            if d.y > 1e-9 { t = min(t,g.railZ/d.y) } else if d.y < -1e-9 { t = min(t,g.sumpTop/d.y) }
            for b in g.banks {
                let du = d.x*b.out.x+d.y*b.out.z, dw = d.x*b.axis.x+d.y*b.axis.z
                guard dw > 1e-9 else { continue }
                var s = reach/dw
                if du > 1e-9 { s = min(s,g.blockOut/du) } else if du < -1e-9 { s = min(s,g.blockIn/du) }
                t = max(t,s)
            }
            return t
        }
        var angles = (0..<240).map { Double($0)/240*2 * .pi }
        var corners = [D2(g.crankcaseHalf,g.railZ),D2(-g.crankcaseHalf,g.railZ),D2(g.crankcaseHalf,g.sumpTop),D2(-g.crankcaseHalf,g.sumpTop)]
        for b in g.banks {
            for (u,w) in [(g.blockIn,reach),(g.blockOut,reach)] { let p = b.point(u,0,w); corners.append(D2(p.x,p.z)) }
        }
        for p in corners { let a = atan2(p.x,p.y); angles += [a-1e-5,a,a+1e-5] }
        angles = angles.map { $0 < 0 ? $0+2 * .pi : $0 }.sorted()
        var pts = angles.map { a -> D2 in let d = D2(sin(a),cos(a)); return d*exit(d) }
        // Drop points in the middle of straight runs.
        var i = 0
        while pts.count > 3 && i < pts.count {
            let a = pts[(i+pts.count-1)%pts.count], b = pts[i], c = pts[(i+1)%pts.count]
            let cross = (b.x-a.x)*(c.y-b.y)-(b.y-a.y)*(c.x-b.x)
            if abs(cross) < 1e-7 || simd_distance(a,b) < 1e-4 { pts.remove(at:i) } else { i += 1 }
        }
        return pts
    }

    mutating func crankcase() {
        switch e.arrangement {
        case .radial: radialCrankcase(); return
        case .opposedPiston: opposedCrankcases(); return
        default: break
        }
        starPrism(crankcaseOutline(),centre:D2(0,0),-g.blockHalf,g.blockHalf,blockPaint,.castArmor) { p,y in D3(p.x,y,p.y) }
        // Cast ribs at every bulkhead, and the pan rails, where the crankcase sides are open.
        if [.inline,.vee,.broadArrow].contains(e.arrangement) {
            for j in 0...e.perBank {
                let y = (Double(e.perBank)/2-Double(j))*g.pitch
                for sx in [1.0,-1.0] {
                    box(centre:D3(sx*(g.crankcaseHalf+c(0.009)),y,c(-0.035)),size:D3(c(0.018),k(0.026),c(0.25)),blockPaint,.castArmor)
                }
            }
            for sx in [1.0,-1.0] {
                box(centre:D3(sx*(g.crankcaseHalf+c(0.012)),0,c(-0.162)),size:D3(c(0.024),2*g.blockHalf,c(0.016)),blockPaint,.castArmor)
                box(centre:D3(sx*(g.crankcaseHalf+c(0.012)),0,g.railZ-c(0.006)),size:D3(c(0.024),2*g.blockHalf,c(0.014)),blockPaint,.castArmor)
            }
        }
        guard g.hasSump else { return }
        // Oil sump with its cooling fins.
        let narrow = g.crankcaseHalf/c(0.30)
        let sump = [D2(-0.312,-0.170),D2(0.312,-0.170),D2(0.312,-0.186),D2(0.292,-0.188),D2(0.226,-0.330),D2(-0.226,-0.330),D2(-0.292,-0.188),D2(-0.312,-0.186)]
        prismXZ(sump.map { D2($0.x*narrow,$0.y)*g.kc },-g.blockHalf+k(0.005),g.blockHalf-k(0.005),P.darkPaint,.metal)
        for n in 0..<5 {
            let y = (Double(n)-2)*g.blockHalf*0.4
            box(centre:D3(0,y,g.sumpBottom-c(0.006)),size:D3(c(0.40)*narrow,k(0.016),c(0.014)),P.darkPaint,.metal)
        }
        let plug = -min(k(0.45),g.blockHalf-k(0.06))
        cylinder(D3(c(0.12)*narrow,plug,g.sumpBottom),D3(c(0.12)*narrow,plug,g.sumpBottom-c(0.014)),k(0.016),P.steel,.blackenedSteel,sides:6)
    }

    /// A radial's crankcase: a many-sided drum with a boss under every cylinder, and its nose towards the flywheel.
    mutating func radialCrankcase() {
        let r = g.radialCase, n = e.perBank*max(1,e.rows)
        let sides = max(10,2*e.perBank)
        let outline = (0..<sides).map { i -> D2 in let a = 2 * Double.pi*(Double(i)+0.5)/Double(sides); return D2(r*sin(a),r*cos(a)) }
        prismXZ(outline,-g.blockHalf,g.blockHalf,P.alloy,.castArmor)
        for b in g.banks.prefix(n) {
            let y = b.cylinders[0]
            cylinder(b.point(0,y,r*0.9),b.point(0,y,r+0.012),k(0.105),P.alloy,.castArmor,sides:12)
        }
        // Nose case towards the flywheel, and the band joining the rows.
        lathe(D3(0,-g.blockHalf,0),D3(0,-1,0),[D2(r*0.96,0),D2(r*0.9,k(0.03)),D2(r*0.62,k(0.06)),D2(r*0.62,k(0.02)+g.housingDepth*0.35),D2(0,k(0.02)+g.housingDepth*0.35)],
              P.alloy,.castArmor,sides:max(12,sides))
        for y in [g.blockHalf-k(0.01),-g.blockHalf+k(0.01)] {
            cylinder(D3(0,y-k(0.006),0),D3(0,y+k(0.006),0),r+k(0.008),P.darkPaint,.metal,sides:sides)
        }
    }

    /// An opposed-piston engine's two crank housings, one at each end of the cylinders.
    mutating func opposedCrankcases() {
        let b = g.banks[0], d = g.crankOffset, half = g.blockHalf
        for s in [1.0,-1.0] {
            var pts = Self.circle(D2(0,s*d),c(0.24),20)
            pts += [D2(k(-0.17),s*0.55*d),D2(k(0.17),s*0.55*d)]
            bankPrism(b,Self.convexHull(pts),-half,half,blockPaint,.castArmor)
            // Bearing caps along the housing.
            for j in 0...e.perBank {
                let y = (Double(e.perBank)/2-Double(j))*g.pitch
                for su in [1.0,-1.0] {
                    bankBox(b,D3(su*(c(0.24)+0.006),y,s*d),D3(0.014,k(0.03),c(0.22)),blockPaint,.castArmor)
                }
            }
        }
        // The lower housing carries the oil.
        let s = b.angle < .pi/4 ? -1.0 : 1.0
        bankBox(b,D3(0,0,s*(d+c(0.24)+0.012)),D3(c(0.36),2*half-k(0.02),0.024),P.darkPaint,.metal)
    }

    // MARK: - Bearers

    /// Mounting feet on the crankcase and box-section bearers from the hull floor up to them.
    mutating func mounts() {
        let floor = floorZ
        if e.arrangement == .turbine { turbineMounts(); return }
        if e.arrangement == .radial {
            // A cradle under each end of the crankcase.
            let r = g.radialCase
            for y in [g.blockHalf-k(0.04),-g.blockHalf+k(0.04)] {
                box(D3(-r*0.55,y-k(0.03),floor),D3(r*0.55,y+k(0.03),-r*0.78),P.darkPaint,.paintedSteel)
                box(D3(-r*0.70,y-k(0.05),floor),D3(r*0.70,y+k(0.05),floor+0.012),P.darkPaint,.paintedSteel)
                for sx in [1.0,-1.0] {
                    cylinder(D3(sx*r*0.4,y,-r*0.78),D3(sx*r*0.4,y,-r*0.78+c(0.04)),c(0.036),P.rubber,.rubber,sides:10)
                }
            }
            for sx in [1.0,-1.0] {
                box(D3(sx*r*0.55-0.04,-g.blockHalf+k(0.01),floor),D3(sx*r*0.55+0.04,g.blockHalf-k(0.01),floor+0.07),P.darkPaint,.paintedSteel)
            }
            return
        }
        let feetZ = min(g.feetZ,0)
        for y in [g.feetFront,g.feetRear] {
            for sx in [1.0,-1.0] {
                let x = sx*g.feetX, inner = sx*g.crankcaseHalf
                box(centre:D3((x+inner)/2,y,feetZ+c(0.075)),size:D3(abs(x-inner)+0.02,k(0.07),c(0.022)),P.steel,.blackenedSteel)
                box(centre:D3((x+inner)/2-sx*0.01,y,feetZ+c(0.115)),size:D3(abs(x-inner)-0.02,k(0.012),c(0.07)),P.steel,.blackenedSteel)
                cylinder(D3(x,y,feetZ+c(0.064)),D3(x,y,feetZ+c(0.056)),c(0.045),P.steel,.blackenedSteel,sides:12)
                cylinder(D3(x,y,feetZ+c(0.056)),D3(x,y,feetZ+c(0.016)),c(0.036),P.rubber,.rubber,sides:12)
                cylinder(D3(x,y,feetZ+c(0.016)),D3(x,y,feetZ),c(0.048),P.steel,.blackenedSteel,sides:12)
            }
        }
        for sx in [1.0,-1.0] {
            let x = sx*g.feetX
            box(D3(x-0.05,g.feetRear-k(0.05),floor),D3(x+0.05,g.feetFront+k(0.05),feetZ),P.darkPaint,.paintedSteel)
            box(D3(x-0.07,g.feetRear-k(0.05),floor),D3(x+0.07,g.feetFront+k(0.05),floor+0.012),P.darkPaint,.paintedSteel)
            box(D3(x-0.065,g.feetRear-k(0.05),feetZ-0.012),D3(x+0.065,g.feetFront+k(0.05),feetZ),P.darkPaint,.paintedSteel)
        }
    }

    // MARK: - Timing case

    /// Where each camshaft or cam drive meets the timing case, and its gear's radius.
    func camDrives() -> [(D2,Double)] {
        var drives: [(D2,Double)] = []
        for b in g.banks {
            switch e.effectiveValvetrain {
            case .overheadCam?:
                let p = b.point(0,0,g.deck+k(0.21)); drives.append((D2(p.x,p.z),k(0.135)))
                let q = b.point(0,0,(g.deck+k(0.21))*0.55); drives.append((D2(q.x,q.z),k(0.12)))
            case .twinCam?:
                for u in [-0.05,0.05] { let p = b.point(k(u),0,g.deck+k(0.21)); drives.append((D2(p.x,p.z),k(0.11))) }
                let q = b.point(0,0,(g.deck+k(0.21))*0.55); drives.append((D2(q.x,q.z),k(0.12)))
            case .sleeve?:
                let p = b.point(k(-0.15),0,g.deck*0.45); drives.append((D2(p.x,p.z),k(0.08)))
            default:
                let p = b.point(k(-0.05),0,g.crankRadius+0.3*g.rod); drives.append((D2(p.x,p.z),k(0.09)))
            }
        }
        return drives
    }

    mutating func frontCase() {
        switch e.arrangement {
        case .radial: radialAccessoryCase(); return
        case .opposedPiston: opposedFrontCase(); return
        default: break
        }
        let half = g.blockHalf, front = g.caseFront
        let drives = camDrives()
        var outline: [D2] = Self.circle(D2(0,0),c(0.165))
        for (p,r) in drives { outline += Self.circle(p,r) }
        // Bosses for whatever the gear train drives off the case face: the magnetos, and a generator standing in front.
        for p in magnetoMounts() { outline += Self.circle(D2(p.x,p.z),k(0.068)) }
        if !g.generatorOnSide { outline += Self.circle(D2(g.generator.x,g.generator.z),k(0.075)) }
        if !e.isAirCooled { for sx in [1.0,-1.0] { outline += Self.circle(D2(sx*c(0.25),c(0.0)),k(0.08)) } }
        let caseOutline = Self.convexHull(outline)
        prismXZ(caseOutline,half,front-k(0.015),blockPaint,.castArmor)
        prismXZ(caseOutline.map { $0*0.985 },front-k(0.015),front,blockPaint,.metal)
        for (p,r) in drives where r > k(0.1) {
            let rr = r-k(0.005)
            lathe(D3(p.x,front,p.y),D3(0,1,0),[D2(rr,0),D2(rr,k(0.012)),D2(rr-k(0.008),k(0.018)),D2(0,k(0.018))],blockPaint,.metal,sides:16)
        }
        let camTop = drives.map(\.0.y).max() ?? 0
        box(centre:D3(0,front+k(0.02),max(camTop-k(0.15),c(0.165)+k(0.05))),size:D3(k(0.24),k(0.006),k(0.07)),P.cream,.enamel)
        // Lifting eye on top of the case.
        let caseTop = caseOutline.map(\.y).max() ?? camTop
        box(centre:D3(0,front-k(0.035),caseTop+k(0.035)),size:D3(0.024,k(0.07),k(0.03)),blockPaint,.castArmor)
        pipe([D3(0,front-k(0.065),caseTop+k(0.045)),D3(0,front-k(0.059),caseTop+k(0.08)),D3(0,front-k(0.035),caseTop+k(0.095)),
              D3(0,front-k(0.011),caseTop+k(0.08)),D3(0,front-k(0.005),caseTop+k(0.045))],0.008,P.steel,.blackenedSteel,sides:6)
        damper(D3(0,front,0))
        // Water pumps on the front cover, their inlets turned down and out.
        guard !e.isAirCooled else { return }
        for sx in [1.0,-1.0] {
            let p = D3(sx*c(0.25),front,c(0.0))
            lathe(p,D3(0,1,0),[D2(k(0.062),0),D2(k(0.062),k(0.03)),D2(k(0.05),k(0.05)),D2(k(0.03),k(0.058)),D2(0,k(0.06))],blockPaint,.metal,sides:12)
            let inlet = p+D3(sx*k(0.115),k(0.03),k(-0.075))
            pipe(Self.fillet([p+D3(sx*k(0.03),k(0.03),k(-0.02)),p+D3(sx*k(0.075),k(0.03),k(-0.045)),inlet],k(0.02),2),k(0.024),blockPaint,.metal,sides:8)
            cylinder(inlet,inlet+D3(sx*k(0.02),0,k(-0.012)),k(0.029),P.rubber,.rubber,sides:8)
        }
    }

    /// Damper pulley and power take-off on a crank nose.
    mutating func damper(_ at: D3) {
        lathe(at,D3(0,1,0),[D2(k(0.04),0),D2(k(0.125),0),D2(k(0.125),k(0.033)),D2(k(0.08),k(0.039)),D2(k(0.105),k(0.043)),
                            D2(k(0.105),k(0.047)),D2(k(0.092),k(0.0575)),D2(k(0.105),k(0.068)),D2(k(0.105),k(0.072)),D2(k(0.04),k(0.074)),
                            D2(k(0.068),k(0.074)),D2(k(0.068),k(0.081)),D2(k(0.062),k(0.081)),D2(k(0.062),k(0.095)),D2(0,k(0.095))],P.steel,.blackenedSteel,sides:18)
        box(centre:at+D3(0,k(0.016),k(0.124)),size:D3(k(0.008),k(0.03),k(0.006)),P.cream,.enamel)
    }

    /// An opposed-piston engine's front covers: one over each crank nose, with its damper.
    mutating func opposedFrontCase() {
        let b = g.banks[0], d = g.crankOffset
        var pts = Self.circle(D2(0,d),c(0.22),18)+Self.circle(D2(0,-d),c(0.22),18)
        pts += [D2(k(-0.16),0),D2(k(0.16),0)]
        // The generator's drive boss on the intake side.
        let gen = b.local(g.generator.x,g.generator.z)
        pts += Self.circle(gen,k(0.075),12)
        prism(Self.convexHull(pts),g.blockHalf,g.caseFront,blockPaint,.castArmor) { p,y in b.point(p.x,y,p.y) }
        for s in [1.0,-1.0] { damper(b.point(0,g.caseFront,s*d)) }
        let top = b.point(0,g.caseFront-k(0.035),d+c(0.22)+k(0.02))
        box(centre:top,size:D3(0.024,k(0.07),k(0.03)),blockPaint,.castArmor)
    }

    /// A radial's accessory section behind its cylinders: the induction plenum, then the accessory case and its cover.
    mutating func radialAccessoryCase() {
        let r = g.radialCase, y0 = g.blockHalf
        lathe(D3(0,y0,0),D3(0,1,0),[D2(r*0.95,0),D2(r*0.95,k(0.10)),D2(r*0.80,k(0.13)),D2(r*0.72,k(0.14)),D2(r*0.72,g.caseFront-y0-k(0.03)),
                                    D2(r*0.66,g.caseFront-y0),D2(0,g.caseFront-y0)],P.alloy,.castArmor,sides:18)
        for i in 0..<8 {
            let a = 2 * Double.pi*Double(i)/8
            cylinder(D3(r*0.6*sin(a),g.caseFront-k(0.01),r*0.6*cos(a)),D3(r*0.6*sin(a),g.caseFront+k(0.012),r*0.6*cos(a)),k(0.012),P.steel,.blackenedSteel,sides:6)
        }
        box(centre:D3(0,g.caseFront+k(0.005),r*0.35),size:D3(k(0.20),k(0.01),k(0.06)),P.cream,.enamel)
    }

    // MARK: - Flywheel end

    mutating func flywheel() {
        switch e.arrangement {
        case .radial: radialFlywheel(); return
        case .opposedPiston: opposedGearCase(); return
        default: break
        }
        let half = g.blockHalf, depth = g.housingDepth, r = g.flywheelRadius
        lathe(D3(0,-half,0),D3(0,-1,0),[D2(r-c(0.010),0),D2(r+c(0.010),0),D2(r+c(0.010),k(0.007)),D2(r,k(0.015)),D2(r,depth-k(0.015)),
                                      D2(r-c(0.012),depth),D2(k(0.075),depth),D2(k(0.075),depth-k(0.012))],blockPaint,.castArmor,sides:24)
        for n in 0..<8 {
            let a = 2 * Double.pi*(Double(n)+0.5)/8
            if abs(remainder(a-g.starterAngle*starterSide,2 * .pi)) < 0.45 { continue }
            let d = D3(sin(a),0,cos(a))
            let p0 = D3(0,-half-depth-k(0.004),0)+k(0.085)*d, p1 = D3(0,-half-depth-k(0.004),0)+(r-c(0.015))*d
            orientedBox(centre:(p0+p1)/2+D3(0,k(0.004),0),axes:(d,D3(0,1,0),simd_normalize(simd_cross(d,D3(0,1,0)))),
                        half:D3(simd_distance(p0,p1)/2,k(0.006),k(0.008)),blockPaint,.castArmor)
        }
        outputFlange(D3(0,g.face,0),to:g.outputFace)
        // Rear lifting eye on the housing.
        let eyeZ = r+k(0.02)
        box(centre:D3(0,-half-k(0.067),eyeZ),size:D3(0.024,k(0.07),k(0.03)),blockPaint,.castArmor)
        pipe([D3(0,-half-k(0.097),eyeZ+k(0.01)),D3(0,-half-k(0.091),eyeZ+k(0.045)),D3(0,-half-k(0.067),eyeZ+k(0.06)),
              D3(0,-half-k(0.043),eyeZ+k(0.045)),D3(0,-half-k(0.037),eyeZ+k(0.01))],0.008,P.steel,.blackenedSteel,sides:6)
    }

    /// The flange the propeller shaft's companion flange bolts to.
    mutating func outputFlange(_ at: D3,to face: Double) {
        let depth = at.y-face
        cylinder(at,at-D3(0,depth*2/3,0),k(0.045),P.machined,.polishedSteel,sides:12)
        cylinder(at-D3(0,depth*2/3,0),D3(at.x,face,at.z),k(0.085),P.machined,.polishedSteel,sides:16)
    }

    /// A radial's flywheel: its bell behind the cooling fan, the clutch end facing the gearbox.
    mutating func radialFlywheel() {
        let r = g.flywheelRadius, y0 = -g.blockHalf-g.housingDepth*0.45
        lathe(D3(0,y0,0),D3(0,-1,0),[D2(k(0.10),0),D2(r,k(0.01)),D2(r,g.housingDepth*0.55-k(0.015)),D2(r-k(0.015),g.housingDepth*0.55),
                                     D2(k(0.075),g.housingDepth*0.55)],blockPaint,.castArmor,sides:24)
        outputFlange(D3(0,g.face,0),to:g.outputFace)
    }

    /// An opposed-piston engine's rear gear train: both cranks geared to the output between them.
    mutating func opposedGearCase() {
        let b = g.banks[0], d = g.crankOffset
        var pts = Self.circle(D2(0,d),c(0.26),18)+Self.circle(D2(0,-d),c(0.26),18)+Self.circle(D2(0,0),k(0.16),14)
        pts += [D2(k(-0.2),0),D2(k(0.2),0)]
        let outline = Self.convexHull(pts)
        prism(outline,g.face,-g.blockHalf,blockPaint,.castArmor) { p,y in b.point(p.x,y,p.y) }
        for s in [1.0,-1.0] {
            let p = b.point(0,g.face,s*d)
            lathe(p,D3(0,-1,0),[D2(c(0.17),0),D2(c(0.17),k(0.012)),D2(c(0.15),k(0.02)),D2(0,k(0.02))],blockPaint,.metal,sides:14)
        }
        outputFlange(D3(0,g.face,0),to:g.outputFace)
        let top = Self.convexHull(pts).map { b.point($0.x,0,$0.y).z }.max() ?? d
        box(centre:D3(0,g.face+k(0.06),top+k(0.03)),size:D3(0.024,k(0.07),k(0.03)),blockPaint,.castArmor)
    }

    /// The electric starter, its pinion on the flywheel ring, at the original's 115°.
    mutating func starter() {
        if e.arrangement == .radial {
            let r = g.radialCase, p = D3(r*0.42,g.caseFront,-r*0.30)
            cylinder(p,p+D3(0,k(0.03),0),k(0.07),P.steel,.blackenedSteel,sides:12)
            cylinder(p+D3(0,k(0.03),0),p+D3(0,k(0.20),0),k(0.058),P.darkPaint,.metal,sides:12)
            lathe(p+D3(0,k(0.20),0),D3(0,1,0),[D2(k(0.058),0),D2(k(0.045),k(0.02)),D2(0,k(0.025))],P.darkPaint,.metal,sides:12)
            return
        }
        let pinion = c(0.30), a = g.starterAngle*starterSide
        let sx = pinion*sin(a), sz = pinion*cos(a), face = g.face
        cylinder(D3(sx,face,sz),D3(sx,face-k(0.03),sz),k(0.075),P.steel,.blackenedSteel,sides:12)
        cylinder(D3(sx,face-k(0.03),sz),D3(sx,g.starterEnd+k(0.03),sz),k(0.062),P.darkPaint,.metal,sides:12)
        lathe(D3(sx,g.starterEnd+k(0.03),sz),D3(0,-1,0),[D2(k(0.062),0),D2(k(0.05),k(0.02)),D2(k(0.02),k(0.03)),D2(0,k(0.03))],P.darkPaint,.metal,sides:12)
        cylinder(D3(sx,face-k(0.06),sz+k(0.075)),D3(sx,face-k(0.16),sz+k(0.075)),k(0.032),P.darkPaint,.metal,sides:10)
    }

    /// A twin's gear case: both flywheels drive one output flange between them.
    mutating func transferCase() {
        guard unitCentres.count == 2 else { return }
        let y0 = g.face-k(0.005), y1 = g.face-k(0.17)
        var pts = Self.circle(D2(unitCentres[0],0),c(0.24),18)+Self.circle(D2(unitCentres[1],0),c(0.24),18)+Self.circle(D2(0,0),k(0.15),14)
        pts += [D2(0,c(0.24)),D2(0,-c(0.26))]
        let outline = Self.convexHull(pts)
        prismXZ(outline,y1,y0,blockPaint,.castArmor)
        for x in unitCentres+[0] {
            lathe(D3(x,y1,0),D3(0,-1,0),[D2(x == 0 ? k(0.12) : c(0.16),0),D2(x == 0 ? k(0.12) : c(0.16),k(0.012)),D2(0,k(0.014))],blockPaint,.metal,sides:14)
        }
        outputFlange(D3(0,y1,0),to:y1-k(0.045))
        let top = outline.map(\.y).max() ?? c(0.24)
        box(centre:D3(0,(y0+y1)/2,top+k(0.03)),size:D3(0.024,k(0.07),k(0.03)),blockPaint,.castArmor)
    }

    // MARK: - Accessories

    mutating func generator() {
        let gp = g.generator
        if !g.generatorOnSide {
            // Gear-driven, standing out in front of the timing case (behind a radial's accessory case).
            let y0 = e.arrangement == .radial ? g.caseFront : g.caseFront-k(0.01)
            cylinder(D3(gp.x,y0,gp.z),D3(gp.x,y0+k(0.03),gp.z),k(0.06),blockPaint,.castArmor,sides:12)
            cylinder(D3(gp.x,y0+k(0.03),gp.z),D3(gp.x,y0+k(0.30),gp.z),k(0.085),P.darkPaint,.metal,sides:14,caps:false)
            lathe(D3(gp.x,y0+k(0.30),gp.z),D3(0,1,0),[D2(k(0.085),0),D2(k(0.07),k(0.03)),D2(k(0.03),k(0.04)),D2(0,k(0.04))],P.darkPaint,.metal,sides:14)
            lathe(D3(gp.x,y0+k(0.03),gp.z),D3(0,-1,0),[D2(k(0.085),0),D2(0,0.001)],P.darkPaint,.metal,sides:14)
            box(centre:D3(gp.x,y0+k(0.16),gp.z+k(0.098)),size:D3(k(0.07),k(0.10),k(0.04)),blockPaint,.metal)
            return
        }
        // Belt-driven from the crank pulley, with its cooling fan, on the side of the crankcase.
        cylinder(gp-D3(0,k(0.16),0),gp+D3(0,k(0.15),0),k(0.085),P.darkPaint,.metal,sides:14,caps:false)
        lathe(gp+D3(0,k(0.15),0),D3(0,1,0),[D2(k(0.085),0),D2(k(0.07),k(0.03)),D2(k(0.03),k(0.04)),D2(0,k(0.04))],P.darkPaint,.metal,sides:14)
        lathe(gp-D3(0,k(0.16),0),D3(0,-1,0),[D2(k(0.085),0),D2(k(0.075),k(0.02)),D2(0,k(0.022))],P.darkPaint,.metal,sides:14)
        box(centre:gp+D3(0,k(-0.02),k(0.098)),size:D3(k(0.07),k(0.10),k(0.04)),blockPaint,.metal)
        let side = g.accessorySide, xa = gp.x-side*k(0.06), xb = side*g.crankcaseHalf
        box(D3(min(xa,xb),gp.y-k(0.12),gp.z-k(0.045)),D3(max(xa,xb),gp.y-k(0.09),gp.z-k(0.015)),P.steel,.blackenedSteel)
        box(D3(min(xa,xb),gp.y+k(0.09),gp.z-k(0.045)),D3(max(xa,xb),gp.y+k(0.12),gp.z-k(0.015)),P.steel,.blackenedSteel)
        let pulleyY = g.caseFront+k(0.057)
        cylinder(D3(gp.x,gp.y+k(0.19),gp.z),D3(gp.x,pulleyY,gp.z),k(0.012),P.steel,.blackenedSteel,sides:6)
        lathe(D3(gp.x,pulleyY,gp.z),D3(0,1,0),[D2(k(0.012),k(-0.012)),D2(k(0.045),k(-0.012)),D2(k(0.045),k(-0.009)),D2(k(0.035),0),
                                               D2(k(0.045),k(0.009)),D2(k(0.045),k(0.012)),D2(k(0.012),k(0.014))],P.steel,.blackenedSteel,sides:12)
        for n in 0..<6 {
            let a = 2 * Double.pi*Double(n)/6
            box(centre:D3(gp.x+k(0.052)*sin(a),pulleyY-k(0.03),gp.z+k(0.052)*cos(a)),size:D3(k(0.02),k(0.006),k(0.02)),P.dark,.blackenedSteel)
        }
        // The belt wraps the crank pulley's groove and the generator pulley.
        let crankPitch = k(0.098), genPitch = k(0.039)
        let c2 = D2(gp.x,gp.z), dist = simd_length(c2)
        let base = atan2(c2.y,c2.x), alpha = acos(max(-1,min(1,(crankPitch-genPitch)/dist)))
        var belt: [D3] = []
        for n in 0...16 {
            let a = base+alpha+(2 * .pi-2*alpha)*Double(n)/16
            belt.append(D3(crankPitch*cos(a),pulleyY,crankPitch*sin(a)))
        }
        for n in 0...6 {
            let a = base-alpha+2*alpha*Double(n)/6
            belt.append(D3(c2.x+genPitch*cos(a),pulleyY,c2.y+genPitch*sin(a)))
        }
        pipe(belt,k(0.0075),P.rubber,.rubber,sides:4,closed:true)
    }

    mutating func oilFilter() {
        if [.inline,.vee,.broadArrow].contains(e.arrangement) {
            // On the side of the crankcase with the generator.
            let side = g.accessorySide, f = D3(side*(g.crankcaseHalf+c(0.018)),k(0.02),0)
            box(centre:f+D3(side*k(0.025),0,k(0.06)),size:D3(k(0.05),k(0.10),k(0.07)),blockPaint,.castArmor)
            lathe(f+D3(side*k(0.075),0,k(0.025)),D3(0,0,-1),[D2(k(0.05),0),D2(k(0.058),k(0.01)),D2(k(0.058),k(0.17)),D2(k(0.05),k(0.19)),D2(k(0.02),k(0.2)),D2(0,k(0.2))],
                  P.darkPaint,.metal,sides:12)
            return
        }
        // Low on the timing case, pointing forward.
        let b = g.banks[0], f: D3
        if e.arrangement == .opposedPiston { f = b.point(k(0.12),g.caseFront,-0.55*g.crankOffset) }
        else if e.arrangement == .radial { f = D3(0,g.caseFront,-0.5*g.radialCase) }
        else { f = D3(c(0.20),g.caseFront,-c(0.13)) }
        box(centre:f+D3(0,k(-0.02),0),size:D3(k(0.09),k(0.05),k(0.09)),blockPaint,.castArmor)
        lathe(f,D3(0,1,0),[D2(k(0.05),0),D2(k(0.058),k(0.01)),D2(k(0.058),k(0.17)),D2(k(0.05),k(0.19)),D2(k(0.02),k(0.2)),D2(0,k(0.2))],
              P.darkPaint,.metal,sides:12)
    }
}
