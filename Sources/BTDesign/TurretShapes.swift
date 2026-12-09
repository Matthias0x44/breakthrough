import Foundation

/// One stock cross-section of a turret shell: how far it reaches rearward, forward and to each side of the ring centre,
/// and its height above the deck. Form multipliers and panel shifts are measured from these.
public struct ShellStation: Equatable {
    public var rear, front, width, y: Double
}

public extension TurretShell {
    /// The perimeter the stations are drawn round, in units of each station's reach: x forward, y to the right.
    /// Corners run from the rear of the left flank, forward, across the front and back down the right side.
    static let rectanglePlan: [SIMD2<Double>] = [.init(-1,-1),.init(1,-1),.init(1,1),.init(-1,1)]
    static let octagonPlan: [SIMD2<Double>] = [.init(-0.60,-1),.init(0.55,-1),.init(1,-0.53),.init(1,0.53),
                                                .init(0.55,1),.init(-0.60,1),.init(-1,0.52),.init(-1,-0.52)]
    var plan: [SIMD2<Double>] { straightSides == true ? Self.rectanglePlan : Self.octagonPlan }

    /// The shell's stock sections for a ring of radius `r`: a collar just outside the ring and a roof at full height,
    /// with a belt between them for the older octagonal shell. The bustle lengthens the rear.
    func stations(ringRadius r: Double) -> [ShellStation] {
        let tail = bustle, base = r+0.052
        if straightSides == true {
            return [ShellStation(rear:base+tail,front:base,width:base,y:0.015),
                    ShellStation(rear:base+tail,front:base,width:base,y:height)]
        }
        return [ShellStation(rear:base,front:base,width:base,y:0.015),
                ShellStation(rear:r+0.11+tail,front:r+0.13,width:r+0.08,y:height*0.24),
                ShellStation(rear:r*0.82+tail*0.8,front:r*0.80,width:r*0.82,y:height)]
    }

    /// Where a panel corner at perimeter position `u` and section position `v` sits before any shift, relative to the ring
    /// centre: x forward, y to the right. Matches the workshop's loft of an unshifted grid.
    func stockPoint(u: Double,v: Double,ringRadius r: Double) -> SIMD2<Double> {
        let rings = stations(ringRadius:r).enumerated().map { level, s -> [SIMD2<Double>] in
            let section = (form ?? BodyForm())[straightSides == true && level == 1 ? 2 : level]
            return plan.map { p in SIMD2(p.x*(p.x<0 ? s.rear*section.rear : s.front*section.front),p.y*s.width*section.width) }
        }
        let sides = plan.count, left = Int(u), right = (left+1)%sides
        func point(_ row: Int) -> SIMD2<Double> { rings[row][left]+(rings[row][right]-rings[row][left])*(u-Double(left)) }
        let low = min(Int(v),rings.count-2)
        return point(low)+(point(low+1)-point(low))*(v-Double(low))
    }
}

/// Starting shells for a turret. Each is an ordinary shell of panels, so every face, edge and seam stays editable, and
/// each is laid out symmetrically so side-to-side mirroring finds every panel's twin.
public enum TurretShape: String, CaseIterable, Titled {
    case sloped, box, cast, dome, composite
    /// What a newly fitted turret starts as.
    public static let standard = TurretShape.sloped

    public var title: String {
        switch self {
        case .sloped: return "Sloped welded"
        case .box: return "Straight-sided box"
        case .cast: return "Rounded cast"
        case .dome: return "Low dome"
        case .composite: return "Angular composite"
        }
    }
    public var summary: String {
        switch self {
        case .sloped: return "Welded plates sloped back on every side, angled cheeks either side of the front and a short bustle."
        case .box: return "Four upright walls and a flat roof, as on interwar and early-war riveted turrets."
        case .cast: return "A tall cast shell rounded in plan and profile, widest at its belt."
        case .dome: return "A low, wide cast dome with an undercut skirt and almost no bustle."
        case .composite: return "Flat, low slabs: a wide front with sharply angled cheeks and a long bustle."
        }
    }

    /// The shell fitted to a ring of this diameter. Panel shifts scale with the ring, so the shape keeps its proportions
    /// if the ring is resized later.
    public func shell(ringDiameter: Double) -> TurretShell {
        var shell = TurretShell()
        shell.name = title
        let r = max(0.2,ringDiameter/2), base = r+0.052
        switch self {
        case .box:
            return shell
        case .sloped:
            shell.height = 0.78; shell.bustle = 0.36
            let t = shell.bustle, w = base+0.06*r, wall = shell.height-0.015
            let foot: [Double: SIMD2<Double>] = [0:.init(-(base+t),-(w-0.20*r)),0.16:.init(-(base+t)+0.20*r,-w),
                                                 0.64:.init(0.12*r,-w),1:.init(base+0.04*r,-0.74*r)]
            // Insets at the roof for the rear, rear chamfer, flank, cheek and front plates, and across the front.
            shell.form = Self.slab(shell,r:r,foot:foot,insets:[0.10,0.25,0.40,0.42,0.48].map { $0*wall })
        case .composite:
            shell.height = 0.66; shell.bustle = 0.62
            let t = shell.bustle, w = base+0.14*r, wall = shell.height-0.015
            let foot: [Double: SIMD2<Double>] = [0:.init(-(base+t),-(w-0.10*r)),0.10:.init(-(base+t)+0.10*r,-w),
                                                 0.72:.init(0.30*r,-w),1:.init(base+0.20*r,-0.62*r)]
            shell.form = Self.slab(shell,r:r,foot:foot,insets:[0,0.05,0.12,0.10,0.18].map { $0*wall })
        case .cast:
            shell.straightSides = false; shell.height = 0.82; shell.bustle = 0.22
            let t = shell.bustle, belt = Oval(front:r+0.20,rear:r+0.16+t,width:r+0.14,power:2.3)
            shell.form = Self.rounded(shell,r:r,rows:[
                0:Oval(front:1.05*base,rear:1.05*base+0.3*t,width:1.05*base,power:2),
                1:belt,1.45:belt.scaled(0.97),1.75:belt.scaled(0.86),2:belt.scaled(0.62)])
        case .dome:
            shell.straightSides = false; shell.height = 0.58; shell.bustle = 0.04
            let t = shell.bustle, belt = Oval(front:r+0.26,rear:r+0.20+t,width:r+0.24,power:2)
            shell.form = Self.rounded(shell,r:r,rows:[
                0:Oval(front:1.05*base,rear:1.05*base+0.3*t,width:1.05*base,power:2),
                1:belt,1.4:belt.scaled(0.90),1.75:belt.scaled(0.70),2:belt.scaled(0.38)])
        }
        return shell
    }

    /// A shell of flat plates: the base outline is given for the left half, keyed by perimeter position, and every wall
    /// leans in by its own inset at the roof. Each roof corner is where the neighbouring plates' leaned edges meet, so
    /// every wall stays a flat plate.
    private static func slab(_ shell: TurretShell,r: Double,foot left: [Double: SIMD2<Double>],insets: [Double]) -> BodyForm {
        let keys = left.keys.sorted()
        var columns = keys, outline = keys.map { left[$0]! }
        for (u,p) in zip(keys,outline).reversed() {
            let m = PanelGrid.reflection(u,sides:4,frontToBack:false)
            if !columns.contains(where:{ abs($0-m) < 1e-9 }) { columns.append(m); outline.append(SIMD2(p.x,-p.y)) }
        }
        // One inset per edge, from the left rear chamfer forward along the flank and cheek, across the front, back down the
        // right side and finally across the rear plate.
        let half = [insets[1],insets[2],insets[3],insets[4]]
        let perEdge = half+half.dropLast().reversed()+[insets[0]]
        let n = outline.count
        var roof = [SIMD2<Double>]()
        for i in 0..<n {
            let a = (i+n-1)%n
            roof.append(meet(outline[a],outline[i],perEdge[a],outline[i],outline[(i+1)%n],perEdge[i]))
        }
        return form(shell,r:r,rows:[0,1],columns:columns,targets:[outline,roof])
    }
    private static func meet(_ p0: SIMD2<Double>,_ p1: SIMD2<Double>,_ d0: Double,
                             _ q0: SIMD2<Double>,_ q1: SIMD2<Double>,_ d1: Double) -> SIMD2<Double> {
        func inward(_ a: SIMD2<Double>,_ b: SIMD2<Double>) -> SIMD2<Double> {
            let e = b-a, l = max(1e-9,(e*e).sum().squareRoot())
            return SIMD2(-e.y,e.x)/l
        }
        let n0 = inward(p0,p1), n1 = inward(q0,q1)
        let a = p0+n0*d0, e = p1-p0, b = q0+n1*d1, f = q1-q0
        let det = e.x*f.y-e.y*f.x
        guard abs(det) > 1e-9 else { return q0+n1*d1 }
        let s = ((b.x-a.x)*f.y-(b.y-a.y)*f.x)/det
        return a+e*s
    }

    struct Oval {
        var front, rear, width, power: Double
        func scaled(_ k: Double) -> Oval { Oval(front:front*k,rear:rear*k,width:width*k,power:power) }
        func point(_ angle: Double) -> SIMD2<Double> {
            let c = cos(angle), s = sin(angle), e = 2/power
            return SIMD2((c<0 ? rear:front)*copysign(pow(abs(c),e),c),width*copysign(pow(abs(s),e),s))
        }
    }
    /// A cast shell: sixteen panels round, each ring an oval set at the angle of its stock corner.
    private static func rounded(_ shell: TurretShell,r: Double,rows: [Double: Oval]) -> BodyForm {
        let plan = TurretShell.octagonPlan
        var corners = plan.map { atan2($0.y,$0.x) }
        for i in 1..<corners.count where corners[i] < corners[i-1] { corners[i] += 2 * .pi }
        corners.append(corners[0]+2 * .pi)
        let columns = (0..<16).map { Double($0)/2 }
        let angles = columns.map { u -> Double in
            let i = Int(u); return corners[i]+(corners[i+1]-corners[i])*(u-Double(i))
        }
        let levels = rows.keys.sorted()
        return form(shell,r:r,rows:levels,columns:columns,targets:levels.map { v in angles.map { rows[v]!.point($0) } })
    }

    /// Lays out the panel seams and shifts each corner from its stock position to its target, in units of the ring radius.
    private static func form(_ shell: TurretShell,r: Double,rows: [Double],columns: [Double],targets: [[SIMD2<Double>]]) -> BodyForm {
        let sides = shell.plan.count, bands = shell.straightSides == true ? 1 : 2
        var grid = PanelGrid(sides:sides,bands:bands)
        for v in rows where v != v.rounded() { grid.splitRow(at:v) }
        for u in columns where u != u.rounded() { grid.splitColumn(at:u) }
        let order = columns.enumerated().sorted { $0.element < $1.element }.map(\.offset)
        for (i,v) in grid.rows.enumerated() {
            guard let k = rows.firstIndex(of:v) else { continue }
            for (j,index) in order.enumerated() {
                grid.shifts[i][j] = (targets[k][index]-shell.stockPoint(u:grid.columns[j],v:v,ringRadius:r))/r
            }
        }
        var form = BodyForm(); form.grid = grid
        return form
    }
}
