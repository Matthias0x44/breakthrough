import simd
import Foundation
import BTCore

/// The design workshop: a steel-framed assembly hall with an empty build bay in the middle.
/// x runs along the hall (the open door is at +x), z across it, y up. The floor is at y = 0.
public struct WorkshopHall {
    public static let length: Float = 44, width: Float = 26, eave: Float = 9, ridge: Float = 12.5
    /// Where the camera may go: inside the walls, above the floor and below the trusses.
    public static let interior = (min: V3(-21.4,0.35,-12.4), max: V3(21.4,8.6,12.4))
    /// Bulb positions of the pendant lamps over the build bay.
    public static let lamps: [V3] = [-8.25,-2.75,2.75,8.25].flatMap { x in [-4.5,4.5].map { z in V3(x,6.5,z) } }
    /// Radius of the turntable at the centre of the bay.
    public static let turntable: Float = 4.8

    /// Everything that blocks daylight and casts sun shadows.
    public var structure = Mesh()
    /// Glazing, the open doorway's view and lamp bulbs: light sources, never shadow casters.
    public var glow = Mesh()

    static let bays = 8
    static func frame(_ i: Int) -> Float { -length/2 + Float(i)*length/Float(bays) }

    // Paint, linear pigments.
    static let steelwork = V3(0.33,0.40,0.38), claddingPaint = V3(0.56,0.59,0.56), roofPaint = V3(0.50,0.52,0.50)
    static let plinth = V3(0.45,0.44,0.40), slab = V3(0.52,0.50,0.46)
    static let craneYellow = V3(0.86,0.64,0.10), marking = V3(0.82,0.66,0.12), white = V3(0.80,0.80,0.76)
    static let toolRed = V3(0.62,0.08,0.06), rackBlue = V3(0.12,0.25,0.50), rackOrange = V3(0.85,0.38,0.08)
    static let timber = V3(0.50,0.38,0.24), office = V3(0.66,0.62,0.52), dark = V3(0.10,0.11,0.11)
    static let windowLight = V3(0.80,0.85,0.90), skylightLight = V3(0.86,0.90,0.95), bulb = V3(1.0,0.80,0.55)

    public init() {
        floor()
        walls()
        roof()
        crane()
        lighting()
        buildBay()
        props()
        outside()
    }

    // MARK: Floor and bay markings

    mutating func floor() {
        let nx = 16, nz = 8, dx = Self.length/Float(nx), dz = Self.width/Float(nz)
        for i in 0..<nx { for j in 0..<nz {
            let x = -Self.length/2+Float(i)*dx, z = -Self.width/2+Float(j)*dz
            structure.quad(V3(x,0,z),V3(x,0,z+dz),V3(x+dx,0,z+dz),V3(x+dx,0,z),Self.slab,.slab)
        }}
    }

    mutating func buildBay() {
        // Hazard border round the bay, painted on the slab.
        let hx: Float = 9, hz: Float = 6, b: Float = 0.32, y: Float = 0.004
        func strip(_ x0: Float,_ z0: Float,_ x1: Float,_ z1: Float,_ c: V3,_ m: Surface) {
            structure.quad(V3(x0,y,z0),V3(x0,y,z1),V3(x1,y,z1),V3(x1,y,z0),c,m)
        }
        strip(-hx,-hz,hx,-hz+b,Self.marking,.hazard); strip(-hx,hz-b,hx,hz,Self.marking,.hazard)
        strip(-hx,-hz+b,-hx+b,hz-b,Self.marking,.hazard); strip(hx-b,-hz+b,hx,hz-b,Self.marking,.hazard)
        // Walkway lines along the hall and a stop line at the doorway.
        for z: Float in [-8.6,8.6] { strip(-20.5,z-0.06,21.2,z+0.06,Self.marking,.floorPaint) }
        strip(20.6,-5,20.8,5,Self.white,.floorPaint)
        // Turntable: a low steel deck flush with a recessed pit ring.
        let r = Self.turntable
        structure.tube(V3(0,0,0),V3(0,0.05,0),r,r,V3(0.32,0.34,0.33),.paintedSteel,48)
        annulus(center:V3(0,0.003,0),inner:r,outer:r+0.18,Self.dark,.trackSteel,sides:48)
        annulus(center:V3(0,0.054,0),inner:0.5,outer:0.72,V3(0.42,0.44,0.43),.bareSteel,sides:24)
        // Degree ticks round the rim, longer every 45°.
        for k in 0..<72 {
            let a = Float(k)*2 * .pi/72, long = k%9 == 0
            let d = V3(cos(a),0,sin(a)), t = V3(-d.z,0,d.x)*(long ? 0.035 : 0.018)
            let r0 = r-(long ? 0.55 : 0.28), r1 = r-0.06, y: Float = 0.053
            structure.quad(d*r0-t+up*y,d*r1-t+up*y,d*r1+t+up*y,d*r0+t+up*y,Self.white,.floorPaint)
        }
    }

    mutating func annulus(center c: V3,inner: Float,outer: Float,_ color: V3,_ m: Surface,sides: Int) {
        for i in 0..<sides {
            let a = Float(i)*2 * .pi/Float(sides), b = Float(i+1)*2 * .pi/Float(sides)
            let d = V3(cos(a),0,sin(a)), e = V3(cos(b),0,sin(b))
            structure.quad(c+d*inner,c+e*inner,c+e*outer,c+d*outer,color,m)
        }
    }

    // MARK: Walls

    mutating func walls() {
        let l = Self.length/2, w = Self.width/2
        let sill: Float = 6, head: Float = 7.6, base: Float = 1.2
        for side: Float in [-1,1] {
            let z = side*w
            // Concrete plinth and a corrugated wall above it, with a window in every bay.
            structure.box(V3(0,base/2,z-side*0.05),V3(Self.length,base,0.3),Self.plinth,.concrete)
            for i in 0..<Self.bays {
                let x0 = Self.frame(i), x1 = Self.frame(i+1), a = x0+0.55, b = x1-0.55
                wall(V3(x0,base,z),V3(x1,base,z),sill-base)
                wall(V3(x0,head,z),V3(x1,head,z),Self.eave-head)
                wall(V3(x0,sill,z),V3(a,sill,z),head-sill)
                wall(V3(b,sill,z),V3(x1,sill,z),head-sill)
                window(from:V3(a,sill,z),to:V3(b,head,z),outward:V3(0,0,side))
            }
            // Columns on the frame lines, with crane brackets and the runway beam.
            for i in 0...Self.bays {
                let x = min(max(Self.frame(i),-l+0.2),l-0.2)
                column(V3(x,0,z-side*0.32))
                structure.box(V3(x,7.55,z-side*0.75),V3(0.26,0.3,0.6),Self.steelwork,.paintedSteel)
            }
            structure.box(V3(0,7.85,z-side*0.9),V3(Self.length-0.4,0.3,0.32),Self.steelwork,.paintedSteel)
            structure.box(V3(0,8.03,z-side*0.9),V3(Self.length-0.4,0.06,0.08),V3(0.3,0.31,0.3),.bareSteel)
        }
        // End walls: a gable at each end. The +x end has the open doorway, the -x end a high window.
        for side: Float in [-1,1] {
            let x = side*l
            let door: Float = 5, doorHead: Float = 6
            if side > 0 {
                endWall(x,-w,-door,0,Self.eave); endWall(x,door,w,0,Self.eave)
                endWall(x,-door,door,doorHead,Self.eave)
                structure.box(V3(x-0.05,base/2,-(w+door)/2),V3(0.3,base,w-door),Self.plinth,.concrete)
                structure.box(V3(x-0.05,base/2,(w+door)/2),V3(0.3,base,w-door),Self.plinth,.concrete)
                // Door posts in hazard paint, the header beam and the rolled-up shutter.
                for z in [-door,door] {
                    structure.box(V3(x-0.25,doorHead/2,z+(z>0 ? 0.15 : -0.15)),V3(0.3,doorHead,0.3),Self.craneYellow,.hazard)
                }
                structure.box(V3(x-0.25,doorHead+0.2,0),V3(0.34,0.4,door*2+0.6),Self.steelwork,.paintedSteel)
                structure.tube(V3(x-0.5,doorHead+0.75,-door-0.1),V3(x-0.5,doorHead+0.75,door+0.1),0.38,0.38,V3(0.42,0.44,0.42),.cladding,10)
                for z in [-door-0.1,door+0.1] { structure.box(V3(x-0.5,doorHead+0.75,z),V3(0.85,0.85,0.06),Self.steelwork,.paintedSteel) }
            } else {
                endWall(x,-w,w,0,Self.eave)
                structure.box(V3(x+0.05,base/2,0),V3(0.3,base,Self.width),Self.plinth,.concrete)
            }
            // Gable, with a window under the ridge at the far end.
            let gable = Self.ridge-Self.eave
            if side > 0 {
                gableWall(x,from:-w,to:w)
            } else {
                gableWall(x,from:-w,to:-3); gableWall(x,from:3,to:w)
                let y0: Float = 9.15, shoulder = Self.eave+gable*(1-3/w), y1 = shoulder-0.15
                for s: Float in [-1,1] {
                    structure.quad(V3(x,y1,s*3),V3(x,shoulder,s*3),V3(x,Self.ridge,0),V3(x,y1,0),Self.claddingPaint,.cladding)
                }
                window(from:V3(x,y0,-3),to:V3(x,y1,3),outward:V3(-1,0,0))
                structure.quad(V3(x,Self.eave,-3),V3(x,Self.eave,3),V3(x,y0,3),V3(x,y0,-3),Self.claddingPaint,.cladding)
            }
        }
    }

    /// A corrugated wall panel from `a` to `b` along the wall, `height` tall.
    mutating func wall(_ a: V3,_ b: V3,_ height: Float) {
        structure.quad(a,a+up*height,b+up*height,b,Self.claddingPaint,.cladding)
    }
    mutating func endWall(_ x: Float,_ z0: Float,_ z1: Float,_ y0: Float,_ y1: Float) {
        structure.quad(V3(x,y0,z0),V3(x,y1,z0),V3(x,y1,z1),V3(x,y0,z1),Self.claddingPaint,.cladding)
    }
    /// The triangular part of an end wall between the eaves and the roof line, over z0...z1.
    mutating func gableWall(_ x: Float,from z0: Float,to z1: Float) {
        func roofY(_ z: Float) -> Float { Self.ridge-(Self.ridge-Self.eave)*abs(z)/(Self.width/2) }
        if z0 < 0 && z1 > 0 {
            gableWall(x,from:z0,to:0); gableWall(x,from:0,to:z1); return
        }
        structure.quad(V3(x,Self.eave,z0),V3(x,roofY(z0),z0),V3(x,roofY(z1),z1),V3(x,Self.eave,z1),Self.claddingPaint,.cladding)
    }

    /// Steel-framed glazing in a wall opening: a glowing pane just outside the wall and a frame of glazing bars.
    mutating func window(from a: V3,to b: V3,outward n: V3) {
        let along = n.z != 0 ? V3(1,0,0) : V3(0,0,1)
        let p0 = a+n*0.06, span = dot(b-a,along), height = b.y-a.y
        glow.quad(p0,p0+up*height,p0+along*span+up*height,p0+along*span,Self.windowLight,.daylight)
        let bars = max(2,Int((span/0.75).rounded()))
        for k in 1..<bars {
            let p = a+along*(span*Float(k)/Float(bars))+n*0.02
            structure.box(p+up*height/2,n.z != 0 ? V3(0.05,height,0.06) : V3(0.06,height,0.05),Self.steelwork,.paintedSteel)
        }
        let mid = a+along*span/2+n*0.02
        structure.box(mid+up*height*0.52,n.z != 0 ? V3(span,0.05,0.06) : V3(0.06,0.05,span),Self.steelwork,.paintedSteel)
        structure.box(mid-n*0.08,n.z != 0 ? V3(span+0.1,0.06,0.2) : V3(0.2,0.06,span+0.1),Self.plinth,.concrete)
    }

    /// An I-section column from the floor to the eaves.
    mutating func column(_ base: V3) {
        let h = Self.eave, c = base+up*h/2
        structure.box(c+V3(0,0,-0.17),V3(0.32,h,0.04),Self.steelwork,.paintedSteel)
        structure.box(c+V3(0,0,0.17),V3(0.32,h,0.04),Self.steelwork,.paintedSteel)
        structure.box(c,V3(0.03,h,0.3),Self.steelwork,.paintedSteel)
        structure.box(base+up*0.02,V3(0.5,0.04,0.5),Self.steelwork,.paintedSteel)
    }

    // MARK: Roof

    /// A point on the roof's underside: t runs from the ridge (0) to the eave (1) on the given side.
    static func roofPoint(_ x: Float,_ t: Float,_ side: Float,drop: Float = 0) -> V3 {
        V3(x,ridge-(ridge-eave)*t-drop,side*t*width/2)
    }

    mutating func roof() {
        let skyFrom: Float = 0.28, skyTo: Float = 0.72
        for side: Float in [-1,1] {
            for i in 0..<Self.bays {
                let x0 = Self.frame(i), x1 = Self.frame(i+1)
                func panel(_ xa: Float,_ xb: Float,_ ta: Float,_ tb: Float) {
                    structure.quad(Self.roofPoint(xa,ta,side),Self.roofPoint(xb,ta,side),Self.roofPoint(xb,tb,side),Self.roofPoint(xa,tb,side),Self.roofPaint,.cladding)
                }
                // Skylights in alternate bays, staggered between the two slopes.
                if (i%2 == 0) == (side < 0) {
                    let a = x0+0.9, b = x1-0.9
                    panel(x0,x1,0,skyFrom); panel(x0,x1,skyTo,1)
                    panel(x0,a,skyFrom,skyTo); panel(b,x1,skyFrom,skyTo)
                    let lift = V3(0,0.05,0)
                    glow.quad(Self.roofPoint(a,skyFrom,side)+lift,Self.roofPoint(b,skyFrom,side)+lift,
                              Self.roofPoint(b,skyTo,side)+lift,Self.roofPoint(a,skyTo,side)+lift,Self.skylightLight,.daylight)
                    for k in 1..<4 {
                        let x = a+(b-a)*Float(k)/4
                        structure.beam(Self.roofPoint(x,skyFrom,side,drop:0.03),Self.roofPoint(x,skyTo,side,drop:0.03),0.05,0.06,Self.steelwork,.paintedSteel)
                    }
                } else {
                    panel(x0,x1,0,1)
                }
            }
            // Purlins along the hall.
            for t: Float in [0.04,0.26,0.5,0.74,0.96] {
                structure.beam(Self.roofPoint(-Self.length/2,t,side,drop:0.12),Self.roofPoint(Self.length/2,t,side,drop:0.12),0.1,0.2,Self.steelwork,.paintedSteel)
            }
        }
        // Trusses on the frame lines, end frames included.
        for i in 0...Self.bays {
            let x = min(max(Self.frame(i),-Self.length/2+0.25),Self.length/2-0.25)
            truss(x)
        }
    }

    mutating func truss(_ x: Float) {
        let w = Self.width/2-0.35, chord: Float = 8.65
        func top(_ z: Float) -> V3 { V3(x,Self.ridge-(Self.ridge-Self.eave)*abs(z)/(Self.width/2)-0.3,z) }
        let c = Self.steelwork
        structure.beam(top(-w),top(0),0.14,0.22,c,.paintedSteel)
        structure.beam(top(0),top(w),0.14,0.22,c,.paintedSteel)
        structure.beam(V3(x,chord,-w),V3(x,chord,w),0.14,0.18,c,.paintedSteel)
        let panels = 10
        for k in 0...panels {
            let z = -w+2*w*Float(k)/Float(panels)
            structure.beam(V3(x,chord,z),top(z),0.08,0.08,c,.paintedSteel)
            if k < panels {
                let z2 = -w+2*w*Float(k+1)/Float(panels)
                // Diagonals lean towards the ridge.
                if z2 <= 0.01 { structure.beam(V3(x,chord,z),top(z2),0.07,0.07,c,.paintedSteel) }
                else { structure.beam(top(z),V3(x,chord,z2),0.07,0.07,c,.paintedSteel) }
            }
        }
        // Knee braces into the columns.
        for s: Float in [-1,1] {
            structure.beam(V3(x,7.9,s*(Self.width/2-0.4)),V3(x,chord,s*(Self.width/2-1.6)),0.1,0.1,c,.paintedSteel)
        }
    }

    // MARK: Overhead crane and lamps

    mutating func crane() {
        let x: Float = -12.5, y: Float = 8.45, span = Self.width/2-0.9
        for dx: Float in [-0.7,0.7] {
            structure.box(V3(x+dx,y,0),V3(0.42,0.72,span*2),Self.craneYellow,.paintedSteel)
        }
        for s: Float in [-1,1] {
            // End carriages riding on the runway rails.
            structure.box(V3(x,y-0.12,s*span),V3(2.8,0.5,0.5),Self.craneYellow,.hazard)
            for dx: Float in [-1.05,1.05] { structure.tube(V3(x+dx,8.18,s*span-0.12),V3(x+dx,8.18,s*span+0.12),0.16,0.16,Self.dark,.bareSteel,10) }
        }
        // Trolley, hoist drum, hook block and the walkway rail along one girder.
        let tz: Float = -2.6
        structure.box(V3(x,y+0.55,tz),V3(2.0,0.42,1.5),Self.craneYellow,.paintedSteel)
        structure.tube(V3(x-0.4,y+0.98,tz-0.55),V3(x-0.4,y+0.98,tz+0.55),0.28,0.28,Self.dark,.bareSteel,12)
        structure.box(V3(x+0.55,y+0.95,tz),V3(0.6,0.5,0.7),V3(0.25,0.27,0.27),.paintedSteel)
        let hook = V3(x,4.6,tz)
        for d: Float in [-0.18,0.18] { structure.line(V3(x+d,y+0.3,tz),hook+V3(d*0.6,0.42,0),0.012,Self.dark,.bareSteel) }
        structure.box(hook+V3(0,0.25,0),V3(0.34,0.5,0.22),Self.craneYellow,.paintedSteel)
        structure.line(hook,hook+V3(0,-0.32,0),0.035,Self.dark,.bareSteel)
        structure.line(hook+V3(0,-0.32,0),hook+V3(0.2,-0.42,0),0.035,Self.dark,.bareSteel)
        structure.line(hook+V3(0.2,-0.42,0),hook+V3(0.24,-0.22,0),0.035,Self.dark,.bareSteel)
        for z in stride(from:-span+0.6,through:span-0.6,by:2.2) {
            structure.line(V3(x+1.05,y+0.36,z),V3(x+1.05,y+1.3,z),0.02,Self.craneYellow,.paintedSteel)
        }
        structure.line(V3(x+1.05,y+1.3,-span+0.6),V3(x+1.05,y+1.3,span-0.6),0.024,Self.craneYellow,.paintedSteel)
    }

    mutating func lighting() {
        // Conduit rails between the trusses carry the pendants.
        for z: Float in [-4.5,4.5] {
            structure.box(V3(0,8.55,z),V3(Self.length-0.5,0.08,0.08),Self.steelwork,.paintedSteel)
        }
        for p in Self.lamps {
            let top = p+up*0.42, rim = p+up*0.02
            structure.line(top+up*0.06,V3(p.x,8.5,p.z),0.012,Self.dark,.bareSteel)
            structure.tube(top+up*0.12,top,0.07,0.09,V3(0.18,0.30,0.24),.enamel,8)
            // Open enamel shade, green outside and white inside.
            let sides = 14
            for i in 0..<sides {
                let a = Float(i)*2 * .pi/Float(sides), b = Float(i+1)*2 * .pi/Float(sides)
                let d = V3(cos(a),0,sin(a)), e = V3(cos(b),0,sin(b))
                structure.quad(top+d*0.1,top+e*0.1,rim+e*0.46,rim+d*0.46,V3(0.18,0.30,0.24),.enamel)
                structure.quad(top+d*0.095-up*0.01,rim+d*0.45-up*0.01,rim+e*0.45-up*0.01,top+e*0.095-up*0.01,V3(0.85,0.85,0.8),.enamel)
            }
            glow.box(p+up*0.12,V3(0.16,0.2,0.16),Self.bulb,.lamp)
        }
    }

    // MARK: Furniture

    mutating func props() {
        // Benches along the far wall.
        for k in 0..<3 {
            bench(V3(-1.5+Float(k)*2.7,0,-11.85))
        }
        structure.box(V3(-0.9,1.04,-11.8),V3(0.26,0.18,0.22),V3(0.2,0.3,0.42),.enamel) // vice body
        structure.box(V3(-0.9,1.0,-11.55),V3(0.08,0.1,0.3),Self.dark,.bareSteel)
        structure.box(V3(2.0,1.03,-11.9),V3(0.5,0.16,0.3),Self.toolRed,.enamel)
        // Tool cabinets.
        for (k,x) in ([-4.9,-4.1,6.9] as [Float]).enumerated() {
            let h: Float = k == 2 ? 1.5 : 1.05
            structure.box(V3(x,h/2,-12.3),V3(0.74,h,0.55),Self.toolRed,.enamel)
            for d in stride(from:Float(0.16),to:h-0.05,by:0.19) {
                structure.box(V3(x,Float(d),-12.02),V3(0.66,0.02,0.02),V3(0.75,0.75,0.72),.polishedSteel)
            }
        }
        // Pallet racking along the near wall, stocked with running gear spares and crates.
        rack(from:-17.5,to:-6.7,z:11.7)
        // Drums by the doorway.
        let drums: [(V3,V3)] = [(V3(18.4,0,10.9),V3(0.10,0.20,0.45)),(V3(19.1,0,11.3),V3(0.55,0.10,0.07)),(V3(18.9,0,10.4),V3(0.10,0.20,0.45)),
                                (V3(19.7,0,10.7),V3(0.30,0.34,0.20)),(V3(18.2,0,11.6),V3(0.30,0.34,0.20)),(V3(-14.8,0,-11.6),V3(0.55,0.10,0.07))]
        for (p,c) in drums { drum(p,c) }
        // Crates by the office and a pallet of armour plate.
        crate(V3(-15.4,0,-6.8),V3(1.2,0.9,1.0)); crate(V3(-15.3,0.9,-6.85),V3(0.9,0.7,0.8)); crate(V3(-14.0,0,-7.2),V3(1.0,0.8,1.2))
        structure.box(V3(14.2,0.07,-10.4),V3(2.4,0.14,1.4),Self.timber,.wood)
        for k in 0..<5 {
            structure.box(V3(14.2+Float(k%2)*0.05,0.17+Float(k)*0.05,-10.4),V3(2.2-Float(k)*0.08,0.045,1.25),V3(0.36,0.36,0.34),.bareSteel)
        }
        engineHoist(V3(11.2,0,-7.6))
        officeBox()
    }

    mutating func bench(_ p: V3) {
        structure.box(p+V3(0,0.9,0),V3(2.4,0.07,0.85),Self.timber,.wood)
        for dx: Float in [-1.1,1.1] { for dz: Float in [-0.36,0.36] {
            structure.box(p+V3(dx,0.45,dz),V3(0.06,0.86,0.06),Self.steelwork,.paintedSteel)
        }}
        structure.box(p+V3(0,0.22,0),V3(2.3,0.04,0.8),Self.steelwork,.paintedSteel)
        structure.box(p+V3(0.5,0.32,0),V3(0.6,0.16,0.4),V3(0.30,0.34,0.20),.metal)
    }

    mutating func drum(_ p: V3,_ c: V3) {
        structure.tube(p,p+up*0.88,0.29,0.29,c,.paintedSteel,12)
        for y: Float in [0.29,0.59] { structure.tube(p+up*y,p+up*(y+0.03),0.3,0.3,c*0.8,.paintedSteel,12) }
    }

    mutating func crate(_ p: V3,_ s: V3) {
        structure.box(p+up*s.y/2,s,Self.timber*0.9,.wood)
        for dz in [-s.z/2-0.01,s.z/2+0.01] { structure.box(p+V3(0,s.y/2,dz),V3(s.x*0.96,0.08,0.02),Self.timber*0.7,.wood) }
    }

    mutating func rack(from x0: Float,to x1: Float,z: Float) {
        let bays = 4, depth: Float = 1.1, levels: [Float] = [0.18,1.7,3.2]
        for k in 0...bays {
            let x = x0+(x1-x0)*Float(k)/Float(bays)
            for dz: Float in [-depth/2,depth/2] { structure.box(V3(x,2.1,z+dz),V3(0.09,4.2,0.07),Self.rackBlue,.paintedSteel) }
            for y: Float in [0.6,1.5,2.4,3.3] { structure.beam(V3(x,y,z-depth/2),V3(x,y+0.8,z+depth/2),0.03,0.03,Self.rackBlue,.paintedSteel) }
        }
        let span = (x1-x0)/Float(bays)
        for y in levels {
            for dz: Float in [-depth/2,depth/2] { structure.box(V3((x0+x1)/2,y,z+dz),V3(x1-x0,0.12,0.06),Self.rackOrange,.paintedSteel) }
            structure.box(V3((x0+x1)/2,y+0.07,z),V3(x1-x0,0.02,depth),V3(0.36,0.36,0.34),.bareSteel)
        }
        // Contents: stacked road wheels, idlers, crates, track links in a bin.
        for b in 0..<bays {
            let cx = x0+span*(Float(b)+0.5)
            switch b {
            case 0:
                for (i,y) in levels.prefix(2).enumerated() { for s in 0..<3 { roadWheel(V3(cx-0.8+Float(s)*0.8,y+0.08,z),radius:i == 0 ? 0.36 : 0.3) } }
            case 1:
                crate(V3(cx-0.6,levels[0]+0.08,z),V3(1.0,0.8,0.9)); crate(V3(cx+0.6,levels[0]+0.08,z),V3(1.0,0.6,0.9))
                for s in 0..<2 { roadWheel(V3(cx-0.5+Float(s)*1.0,levels[1]+0.08,z),radius:0.42) }
            case 2:
                structure.box(V3(cx,levels[0]+0.4,z),V3(2.2,0.64,0.95),V3(0.30,0.34,0.20),.metal)
                for s in 0..<9 { structure.box(V3(cx-0.9+Float(s)*0.225,levels[0]+0.78,z),V3(0.18,0.06,0.7),V3(0.3,0.3,0.28),.trackSteel) }
                crate(V3(cx,levels[1]+0.08,z),V3(1.6,0.9,0.9))
            default:
                crate(V3(cx,levels[0]+0.08,z),V3(1.4,1.2,1.0))
                for s in 0..<3 { drum(V3(cx-0.7+Float(s)*0.7,levels[1]+0.08,z),V3(0.30,0.34,0.20)) }
            }
            if b%2 == 0 { crate(V3(cx,levels[2]+0.08,z),V3(1.8,0.7,0.9)) }
        }
    }

    mutating func roadWheel(_ p: V3,radius r: Float) {
        // Lying flat on the shelf: rubber tyre, steel disc and hub.
        structure.tube(p,p+up*0.16,r,r,V3(0.12,0.12,0.11),.rubber,14)
        structure.tube(p+up*0.161,p+up*0.17,r*0.78,r*0.78,V3(0.30,0.34,0.20),.paintedSteel,14)
        structure.tube(p+up*0.17,p+up*0.24,r*0.22,r*0.18,V3(0.3,0.3,0.28),.bareSteel,8)
    }

    mutating func engineHoist(_ p: V3) {
        let c = Self.craneYellow
        structure.beam(p+V3(-0.6,0.1,-0.5),p+V3(-0.6,0.1,0.9),0.1,0.1,c,.paintedSteel)
        structure.beam(p+V3(0.6,0.1,-0.5),p+V3(0.6,0.1,0.9),0.1,0.1,c,.paintedSteel)
        structure.beam(p+V3(-0.6,0.1,-0.5),p+V3(0.6,0.1,-0.5),0.1,0.1,c,.paintedSteel)
        structure.beam(p+V3(0,0.1,-0.5),p+V3(0,2.0,-0.3),0.12,0.12,c,.paintedSteel)
        structure.beam(p+V3(0,1.9,-0.45),p+V3(0,2.3,1.4),0.11,0.11,c,.paintedSteel)
        structure.beam(p+V3(0,0.6,-0.4),p+V3(0,1.5,0.4),0.07,0.07,V3(0.3,0.3,0.28),.bareSteel)
        structure.line(p+V3(0,2.25,1.4),p+V3(0,1.5,1.4),0.012,Self.dark,.bareSteel)
        structure.box(p+V3(0,1.42,1.4),V3(0.12,0.16,0.08),Self.dark,.bareSteel)
        for x: Float in [-0.6,0.6] { for z: Float in [-0.45,0.85] { structure.tube(p+V3(x-0.05,0.06,z),p+V3(x+0.05,0.06,z),0.06,0.06,Self.dark,.rubber,6) } }
    }

    mutating func officeBox() {
        // Foreman's office in the far corner, its window lit from inside.
        let x0 = -Self.length/2, x1: Float = -16.8, z0 = -Self.width/2, z1: Float = -7.6, h: Float = 3.1
        let c = Self.office
        structure.quad(V3(x1,0,z0),V3(x1,h,z0),V3(x1,h,-10.9),V3(x1,0,-10.9),c,.paintedSteel)
        structure.quad(V3(x1,0,-8.6),V3(x1,h,-8.6),V3(x1,h,z1),V3(x1,0,z1),c,.paintedSteel)
        structure.quad(V3(x1,0,-10.9),V3(x1,0.95,-10.9),V3(x1,0.95,-8.6),V3(x1,0,-8.6),c,.paintedSteel)
        structure.quad(V3(x1,2.25,-10.9),V3(x1,h,-10.9),V3(x1,h,-8.6),V3(x1,2.25,-8.6),c,.paintedSteel)
        glow.quad(V3(x1-0.03,0.95,-10.9),V3(x1-0.03,2.25,-10.9),V3(x1-0.03,2.25,-8.6),V3(x1-0.03,0.95,-8.6),V3(1.0,0.72,0.42),.lamp)
        for z: Float in [-10.13,-9.37] { structure.box(V3(x1+0.02,1.6,z),V3(0.05,1.3,0.05),Self.steelwork,.paintedSteel) }
        structure.box(V3(x1+0.1,0.95,-9.75),V3(0.25,0.05,2.4),Self.steelwork,.paintedSteel)
        structure.quad(V3(x0,0,z1),V3(x0,h,z1),V3(-19.6,h,z1),V3(-19.6,0,z1),c,.paintedSteel)
        structure.quad(V3(-18.6,0,z1),V3(-18.6,h,z1),V3(x1,h,z1),V3(x1,0,z1),c,.paintedSteel)
        structure.quad(V3(-19.6,2.2,z1),V3(-19.6,h,z1),V3(-18.6,h,z1),V3(-18.6,2.2,z1),c,.paintedSteel)
        structure.quad(V3(-19.6,0,z1+0.04),V3(-19.6,2.2,z1+0.04),V3(-18.6,2.2,z1+0.04),V3(-18.6,0,z1+0.04),V3(0.25,0.36,0.30),.enamel)
        structure.box(V3((x0+x1)/2,h+0.04,(z0+z1)/2),V3(x1-x0,0.08,z1-z0),Self.steelwork,.paintedSteel)
        // Railing and stores on the office roof.
        for z in stride(from:z0+0.4,through:z1,by:1.35) { structure.line(V3(x1,h,z),V3(x1,h+1.05,z),0.025,Self.craneYellow,.paintedSteel) }
        structure.line(V3(x1,h+1.05,z0+0.4),V3(x1,h+1.05,z1),0.03,Self.craneYellow,.paintedSteel)
        structure.line(V3(x1,h+1.05,z1),V3(x0+0.3,h+1.05,z1),0.03,Self.craneYellow,.paintedSteel)
        crate(V3(-20.4,h+0.08,-11.6),V3(1.1,0.8,1.1)); crate(V3(-19.0,h+0.08,-12.0),V3(0.9,0.6,0.8))
    }

    // MARK: The view through the doorway

    mutating func outside() {
        let x = Self.length/2
        glow.quad(V3(x,-0.02,-60),V3(x,-0.02,60),V3(140,-0.02,60),V3(140,-0.02,-60),V3(0.92,0.95,0.98),.daylight)
        glow.quad(V3(140,-0.05,-80),V3(140,60,-80),V3(140,60,80),V3(140,-0.05,80),V3(0.70,0.80,0.92),.daylight)
        // A shed and fence posts across the yard, dark against the snow.
        structure.box(V3(52,3,-14),V3(18,6,10),V3(0.30,0.30,0.30),.cladding)
        structure.box(V3(52,6.4,-14),V3(18.6,0.8,10.6),V3(0.62,0.66,0.68),.slab)
        for z in stride(from:-30 as Float,through:30,by:3.2) { structure.box(V3(38,0.7,z),V3(0.12,1.4,0.12),Self.dark,.wood) }
        structure.box(V3(38,1.1,0),V3(0.05,0.06,60),Self.dark,.wood)
    }
}

extension Mesh {
    /// A rectangular beam from `a` to `b`, `w` wide and `h` deep, kept upright where it can be.
    public mutating func beam(_ a: V3,_ b: V3,_ w: Float,_ h: Float,_ color: V3,_ m: Surface = .paintedSteel) {
        let axis = unit(b-a)
        var side = simd_cross(axis,up)
        if simd_length(side) < 1e-3 { side = V3(1,0,0) }
        side = unit(side)
        let lift = unit(simd_cross(side,axis)), s = side*w/2, l = lift*h/2
        let ra = [a-s-l,a+s-l,a+s+l,a-s+l], rb = ra.map { $0+(b-a) }
        for i in 0..<4 { let j = (i+1)%4; quad(ra[i],ra[j],rb[j],rb[i],color,m) }
        quad(ra[3],ra[2],ra[1],ra[0],color,m); quad(rb[0],rb[1],rb[2],rb[3],color,m)
    }
}

/// The workshop scene for the renderer: one mesh library, the static hall and its light sources.
public struct WorkshopScene {
    public let library: MeshLibrary
    public let structure: MeshID, glow: MeshID
    public let lamps: [V3] = WorkshopHall.lamps
    public init() {
        let hall = WorkshopHall()
        var library = MeshLibrary()
        structure = library.add(hall.structure); glow = library.add(hall.glow)
        self.library = library
    }
    /// Steelwork, walls, floor and furniture. They cast sun shadows.
    public var casters: [DrawBatch] { [DrawBatch(mesh:structure,instances:[Instance(model:.identity)])] }
    /// Glazing, the yard outside and lamp bulbs. They give light and never block it.
    public var emitters: [DrawBatch] { [DrawBatch(mesh:glow,instances:[Instance(model:.identity)])] }
}
