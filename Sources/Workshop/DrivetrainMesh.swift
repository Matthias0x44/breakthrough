import Foundation
import simd
import BTCore
import BTDesign

/// The power train behind the engine, at workshop detail, built from `DrivetrainLayout`:
/// - the clutch housing (or a fluid coupling or torque converter) and the original Breakthrough gearbox
///   (Tools/Blender/Gearbox/build_gearbox.py in Breakthrough Swift): its ribbed case, red top cover, shifter turret and gate,
///   side cover, oil fittings, speedometer boss, mounts and the bevel barrel that carries the cross shaft;
/// - a steering unit on each end of the cross shaft, in the form its type takes;
/// - the final drive housings against the hull sides, their output shafts through the plate to the sprocket hubs;
/// - the driver's seat, levers or wheel, pedals, remote gear lever and the linkage to what they work.
/// The propeller shaft is its own mesh, so moving the engine rebuilds only that.
enum DrivetrainMesh {
    typealias P = EngineMesh
    static let brass = V3(0.72,0.55,0.28), lining = V3(0.36,0.29,0.22), leather = V3(0.20,0.13,0.085), hose = V3(0.09,0.09,0.085)

    static func mesh(_ d: VehicleDesign) -> Mesh {
        var b = DrivetrainMeshBuilder(d)
        b.build()
        return b.mesh
    }

    /// Only the shafts the player has run between fitted parts. With the transmission in its stock place the side shafts
    /// are short couplings, drawn with the final drives.
    static func shaft(_ d: VehicleDesign) -> Mesh {
        var b = DrivetrainMeshBuilder(d)
        b.gearboxSpace=false
        if b.L.connected.contains(.propeller) {
            let main=b.L.shaft(.propeller)
            if main.guides.isEmpty { b.propellerShaft() } else { b.routedShaft(main) }
        }
        if b.L.setback>0 {
            for link in [ShaftLink.left,.right] where b.L.connected.contains(link) { b.routedShaft(b.L.shaft(link)) }
        }
        return b.mesh
    }
}

struct DrivetrainMeshBuilder: MeshKit {
    typealias P = EngineMesh
    var mesh = Mesh()
    let d: VehicleDesign
    let L: DrivetrainLayout
    let floorY: Double
    /// Modelling in the gearbox's own space (the original asset's axes) rather than vehicle space.
    var gearboxSpace = true
    /// Tops of the steering brake levers, where the driver's linkage attaches. Left first.
    var leverTops: [D3] = []
    /// Where the wheel's steering rod or the hydrostatic pump's control is worked from.
    var steeringControl: D3?

    init(_ d: VehicleDesign) { self.d = d; L = d.drivetrainLayout; floorY = HullInterior(d).floorHeight }

    func v(_ p: D3) -> V3 {
        let q = gearboxSpace ? L.vehicle(p) : p
        return V3(Float(q.x),Float(q.y),Float(q.z))
    }

    /// Only the parts fitted in the hull. The driver's place belongs to the steering.
    mutating func build() {
        if L.fitted.contains(.gearbox) { gearbox() }
        if L.fitted.contains(.steering) { steering() }
        if L.fitted.contains(.finalDrive) { finalDrives() }
        if L.fitted.contains(.steering) { driverControls() }
    }

    // MARK: Helpers

    static func roundedRect(_ x0: Double,_ x1: Double,_ y0: Double,_ y1: Double,_ r: Double,_ seg: Int = 3) -> [D2] {
        let corners = [(D2(x1-r,y1-r),0.0),(D2(x0+r,y1-r),0.5),(D2(x0+r,y0+r),1.0),(D2(x1-r,y0+r),1.5)]
        var out: [D2] = []
        for (c,start) in corners {
            for i in 0...seg {
                let a = (start+Double(i)/Double(seg)*0.5) * .pi
                out.append(c+r*D2(cos(a),sin(a)))
            }
        }
        return out
    }

    mutating func bolt(_ p: D3,_ n: D3,r: Double = 0.007,h: Double = 0.006) {
        cylinder(p,p+simd_normalize(n)*h,r,P.steel,.bareSteel,sides:6)
    }

    mutating func boltRing(_ c: D3,axis: D3,radius: Double,count: Int,r: Double = 0.007,h: Double = 0.006) {
        let ax = simd_normalize(axis), (u,w) = Self.frame(ax)
        for i in 0..<count {
            let a = (Double(i)+0.5)/Double(count)*2 * .pi
            bolt(c+radius*(cos(a)*u+sin(a)*w),ax,r:r,h:h)
        }
    }

    /// A flat band wrapped round the cross-shaft axis (vehicle z) from angle `a0` to `a1` in degrees, 0 straight up.
    mutating func band(_ c: D3,radius r: Double,width w: Double,thick t: Double,from a0: Double,to a1: Double,_ col: V3,_ s: Surface) {
        let n = max(4,Int((a1-a0)/12))
        func p(_ a: Double,_ rr: Double,_ dz: Double) -> D3 { let t = a * .pi/180; return c+D3(rr*sin(t),rr*cos(t),dz) }
        for i in 0..<n {
            let x0 = a0+(a1-a0)*Double(i)/Double(n), x1 = a0+(a1-a0)*Double(i+1)/Double(n)
            quad(p(x0,r+t,-w/2),p(x1,r+t,-w/2),p(x1,r+t,w/2),p(x0,r+t,w/2),col,s)
            quad(p(x0,r,-w/2),p(x0,r,w/2),p(x1,r,w/2),p(x1,r,-w/2),col,s)
            quad(p(x0,r,-w/2),p(x1,r,-w/2),p(x1,r+t,-w/2),p(x0,r+t,-w/2),col,s)
            quad(p(x0,r,w/2),p(x0,r+t,w/2),p(x1,r+t,w/2),p(x1,r,w/2),col,s)
        }
    }

    /// A rod with rounded bends, for linkage.
    mutating func rod(_ path: [D3],r: Double = 0.008,_ col: V3 = EngineMesh.machined) {
        var pts: [D3] = []
        for p in path where pts.last.map({ simd_distance($0,p) > 1e-4 }) ?? true { pts.append(p) }
        guard pts.count >= 2 else { return }
        pipe(Self.fillet(pts,0.04),r,col,.polishedSteel,sides:6)
        for p in [pts.first!,pts.last!] { cylinder(p-D3(0,0,0.012),p+D3(0,0,0.012),r*1.8,P.steel,.bareSteel,sides:6) }
    }

    // MARK: Gearbox, in gearbox space

    mutating func gearbox() {
        gearboxSpace = true
        let k = L.k, C = L.shaftSpacing, top = L.caseTop+0.018
        clutchHousing()

        // Case: the original's rounded section, ribbed down the sides and under the floor.
        let len = L.caseFront-L.caseRear
        prismXZ(Self.roundedRect(-0.235*k,0.235*k,-0.43*k,0.17*k,0.05*k),L.caseRear,L.caseFront,P.paint,.paintedSteel)
        let ribs = max(2,Int(len/0.09))
        for i in 0...ribs {
            let y = L.caseFront-0.03-Double(i)*(len-0.06)/Double(ribs)
            for sx in [-1.0,1.0] { box(centre:D3(sx*0.241*k,y,-0.13*k),size:D3(0.012,0.018,0.44*k),P.paint,.paintedSteel) }
            box(centre:D3(0,y,-0.436*k),size:D3(0.38*k,0.018,0.012),P.paint,.paintedSteel)
        }
        for y in [L.caseFront-0.03,L.caseRear+0.03] {
            box(centre:D3(0.17*k,y,top+0.012),size:D3(0.012,0.05,0.024),P.paint,.paintedSteel)
            pipe([D3(0.17*k,y-0.022,top+0.012),D3(0.17*k,y-0.015,top+0.037),D3(0.17*k,y,top+0.047),
                  D3(0.17*k,y+0.015,top+0.037),D3(0.17*k,y+0.022,top+0.012)],0.006,P.steel,.bareSteel,sides:6)
        }
        // Rear face: the input shaft's bearing cap and the selector rail ends.
        cylinder(D3(0,L.caseRear,0),D3(0,L.caseRear-0.016,0),0.058*k,P.paint,.paintedSteel,sides:16)
        boltRing(D3(0,L.caseRear-0.016,0),axis:D3(0,-1,0),radius:0.045*k,count:6)
        let rails = L.gears.rails, step = rails > 1 ? min(0.07,0.22/Double(rails-1)) : 0
        for r in 0..<rails {
            let z = (-0.14-step*Double(r))*k
            cylinder(D3(0.19*k,L.caseRear,z),D3(0.19*k,L.caseRear-0.014,z),0.018,P.steel,.bareSteel,sides:8)
        }
        let mid = (L.caseFront+L.caseRear)/2
        cylinder(D3(0.06*k,mid,-0.442*k),D3(0.06*k,mid,-0.455*k),0.016,P.dark,.blackenedSteel,sides:6)

        // Top cover in the accent colour, bolted down both sides, with the filler and the breather.
        prismXZ(Self.roundedRect(-0.20*k,0.20*k,L.caseTop,top,0.008),L.caseRear+0.012,L.caseFront-0.012,P.accent,.paintedSteel)
        for i in 0..<10 {
            let y = L.caseFront-0.03-Double(i)*(len-0.06)/9
            for sx in [-1.0,1.0] { bolt(D3(sx*0.185*k,y,top),D3(0,0,1)) }
        }
        lathe(D3(-0.12*k,L.caseFront-0.07,top),D3(0,0,1),[D2(0.03,0),D2(0.03,0.014),D2(0.036,0.016),D2(0.036,0.032),D2(0,0.034)],
              P.dark,.blackenedSteel,sides:12)
        lathe(D3(0.12*k,L.caseRear+0.07,top),D3(0,0,1),[D2(0.022,0),D2(0.022,0.03),D2(0.032,0.035),D2(0.032,0.05),D2(0,0.052)],
              P.steel,.bareSteel,sides:10)

        // Shifter turret with a gate slot for each rail.
        let s0 = D3(0,L.shifterY,top)
        lathe(s0,D3(0,0,1),[D2(0.085,0),D2(0.085,0.01),D2(0.06,0.05),D2(0.05,0.075),D2(0,0.076)],P.paint,.paintedSteel,sides:16)
        box(centre:s0+D3(0,0,0.078),size:D3(0.17,0.15,0.008),P.darkPaint,.paintedSteel)
        let xs = (0..<rails).map { 0.20*(Double($0)-Double(rails-1)/2)*0.33 }
        box(centre:s0+D3(0,0,0.0825),size:D3(xs.max()!-xs.min()!+0.014,0.012,0.002),P.dark,.blackenedSteel)
        for x in xs { box(centre:s0+D3(x,0,0.0825),size:D3(0.012,0.11,0.002),P.dark,.blackenedSteel) }
        let boot = s0+D3(0,0,0.07)
        lathe(boot,D3(0,0,1),[D2(0.03,-0.004),D2(0.03,0.01),D2(0.012,0.05),D2(0,0.052)],P.rubber,.rubber,sides:10)
        if L.driver.remoteGearLever {
            // A short stub with a clevis; rods from the driver's remote lever work it.
            cylinder(boot,boot+D3(0,0,0.10),0.010,P.machined,.polishedSteel,sides:8)
            box(centre:boot+D3(0,0,0.10),size:D3(0.03,0.016,0.03),P.steel,.bareSteel)
        } else {
            cylinder(boot,boot+D3(0,0,0.30),0.010,P.machined,.polishedSteel,sides:8)
            lathe(boot+D3(0,0,0.30),D3(0,0,1),[D2(0,-0.01),D2(0.022,-0.004),D2(0.03,0.02),D2(0.022,0.044),D2(0,0.05)],
                  P.dark,.blackenedSteel,sides:12)
        }

        // Side inspection cover over the gear stack, oil cooler fittings and the speedometer take-off.
        let yc0 = L.stackStart-0.01, yc1 = L.stackEnd+0.01
        box(centre:D3(-0.247*k,(yc0+yc1)/2,-0.12*k),size:D3(0.012,abs(yc0-yc1),0.26*k),P.accent,.paintedSteel)
        for i in 0..<6 {
            let y = yc0-0.02-Double(i)*(abs(yc0-yc1)-0.04)/5
            for z in [-0.235*k,-0.005*k] { bolt(D3(-0.253*k,y,z),D3(-1,0,0)) }
        }
        for z in [-0.20*k,-0.25*k] {
            let y = L.caseFront-0.032
            cylinder(D3(-0.235*k,y,z),D3(-0.28*k,y,z),0.011,P.steel,.bareSteel,sides:8)
            cylinder(D3(-0.268*k,y,z),D3(-0.285*k,y,z),0.015,P.steel,.bareSteel,sides:6)
        }
        let sp = D3(-0.235*k,L.caseRear+0.05,-C-0.06*k)
        cylinder(sp,sp+D3(-0.012,0,0),0.022,P.paint,.paintedSteel,sides:10)
        cylinder(sp+D3(-0.012,0,0),sp+D3(-0.032,0,0),0.013,DrivetrainMesh.brass,.polishedSteel,sides:6)

        // Bevel barrel across the hull, carrying the crown wheel and cross shaft, and the extension from the case.
        let R = L.barrelRadius, bh = L.barrelHalf, span = 2*bh
        lathe(D3(-bh,L.apex,-C),D3(1,0,0),[D2(0,0),D2(R,0),D2(R,0.012),D2(R*0.905,0.014),D2(R*0.905,span-0.014),D2(R,span-0.012),
                                           D2(R,span),D2(0,span)],P.paint,.paintedSteel,sides:28)
        lathe(D3(0,0,-C),D3(0,1,0),[D2(0.092*k,L.caseRear+0.002),D2(0.092*k,L.apex+0.15*k)],P.paint,.paintedSteel,sides:20)
        for i in 0..<10 {
            let a = Double(i)/10*2 * .pi
            for sx in [-1.0,1.0] { bolt(D3(sx*(bh-0.005),L.apex+0.181*k*sin(a),-C+0.181*k*cos(a)),D3(sx,0,0)) }
        }
        for sx in [-0.25*k,0.25*k] {
            box(D3(sx-0.035*k,L.apex-0.08*k,L.footZ+0.015),D3(sx+0.035*k,L.apex+0.08*k,-C-0.15*k),P.paint,.paintedSteel)
            box(D3(sx-0.05*k,L.apex-0.10*k,L.footZ),D3(sx+0.05*k,L.apex+0.10*k,L.footZ+0.015),P.darkPaint,.paintedSteel)
        }

        // Mounts: brackets off the case walls onto rubber blocks and floor pads.
        for (x,y) in [(0.27*k,L.caseFront-0.035*k),(-0.27*k,L.caseFront-0.035*k),(0.27*k,L.caseRear+0.035*k),(-0.27*k,L.caseRear+0.035*k)] {
            let sx: Double = x > 0 ? 1 : -1
            box(centre:D3(sx*0.25*k,y,-0.39*k),size:D3(0.05,0.06,0.06)*k,P.paint,.paintedSteel)
            cylinder(D3(x,y,-0.415*k),D3(x,y,-0.445*k),0.032*k,P.rubber,.rubber,sides:10)
            cylinder(D3(x,y,-0.445*k),D3(x,y,L.footZ),0.042*k,P.darkPaint,.paintedSteel,sides:10)
        }

        // Input flange, facing the engine, where the propeller shaft bolts on.
        cylinder(D3(0,-0.012,0),D3(0,0,0),0.04,P.machined,.polishedSteel,sides:12)
        cylinder(D3(0,0,0),D3(0,0.014,0),0.085,P.steel,.bareSteel,sides:16)
        boltRing(D3(0,0.014,0),axis:D3(0,1,0),radius:0.065,count:6)
    }

    /// The clutch bell, or the housing of a fluid coupling or torque converter, between the input flange and the case.
    mutating func clutchHousing() {
        let b = L.bellLength, k = L.k
        switch d.powertrain.clutch.type {
        case .dryMultiPlate,.wetMultiPlate:
            let sy = b/0.268
            lathe(.zero,D3(0,1,0),[D2(0.04,-0.004),D2(0.098,-0.010),D2(0.135,-0.026),D2(0.242,-0.068),D2(0.242,-(b-0.024)),
                                   D2(0.258,-(b-0.020)),D2(0.258,-b)],P.paint,.paintedSteel,sides:32)
            boltRing(D3(0,-(b-0.020),0),axis:D3(0,1,0),radius:0.25,count:16)
            for i in 0..<8 {
                let a = Double(i)/8*2 * .pi, s = D3(sin(a),0,cos(a))
                pipe([D3(0,-0.05,0)+0.15*s,D3(0,-0.07,0)+0.242*s],0.009,P.paint,.paintedSteel,sides:4)
            }
            // The release fork's cross shaft comes out of the bell to an arm the pedal rod pulls.
            let arm = D3(0,-0.236*sy,0.15)
            cylinder(arm+D3(0.19,0,0),arm+D3(0.28,0,0),0.012,P.steel,.bareSteel,sides:8)
            pipe([arm+D3(0.27,0,0),arm+D3(0.27,-0.02,0.13)],0.011,P.steel,.bareSteel,sides:6)
            cylinder(arm+D3(0.255,-0.02,0.13),arm+D3(0.285,-0.02,0.13),0.011,P.machined,.polishedSteel,sides:8)
            if d.powertrain.clutch.type == .wetMultiPlate {
                // Oil feed from the case's cooler fitting into the bell.
                let y = L.caseFront-0.032
                pipe(Self.fillet([D3(-0.285*k,y,-0.20*k),D3(-0.30,y+0.03,-0.20*k),D3(-0.25,-0.16*sy,-0.10)],0.03),0.009,P.copper,.polishedSteel,sides:6)
            }
        case .fluidCoupling:
            lathe(.zero,D3(0,1,0),[D2(0.04,-0.004),D2(0.10,-0.01),D2(0.17,-0.03),D2(0.25,-0.065),D2(0.282,-0.11),D2(0.286,-0.16),
                                   D2(0.282,-0.21),D2(0.26,-0.255),D2(0.255,-0.28),D2(0.275,-0.282),D2(0.275,-b)],P.paint,.paintedSteel,sides:32)
            for i in 0..<5 {
                let y = -0.12-Double(i)*0.02
                lathe(D3(0,y,0),D3(0,1,0),[D2(0.28,0.003),D2(0.298,0.003),D2(0.298,-0.003),D2(0.28,-0.003)],P.paint,.paintedSteel,sides:24)
            }
            boltRing(D3(0,-0.282,0),axis:D3(0,1,0),radius:0.265,count:16)
            cylinder(D3(0,-0.07,0.235),D3(0,-0.085,0.262),0.016,DrivetrainMesh.brass,.polishedSteel,sides:6)
        case .torqueConverter:
            lathe(.zero,D3(0,1,0),[D2(0.04,-0.004),D2(0.10,-0.01),D2(0.18,-0.03),D2(0.27,-0.07),D2(0.30,-0.12),D2(0.305,-0.17),
                                   D2(0.305,-0.26),D2(0.29,-0.30),D2(0.275,-0.33),D2(0.29,-0.335),D2(0.29,-b)],P.paint,.paintedSteel,sides:32)
            boltRing(D3(0,-0.335,0),axis:D3(0,1,0),radius:0.28,count:18)
            // Oil cooler lines from the converter down to the case's fittings.
            let y = L.caseFront-0.032
            for (i,z) in [-0.20*k,-0.25*k].enumerated() {
                let off = 0.035*Double(i)
                pipe(Self.fillet([D3(-0.28,-0.20-off,-0.10),D3(-0.33,-0.22-off,z),D3(-0.30*k,y,z)],0.03),0.010,DrivetrainMesh.hose,.rubber,sides:6)
            }
        }
    }

    // MARK: Steering units, in vehicle space

    mutating func steering() {
        gearboxSpace = false
        let s = d.powertrain.steering, c = L.cross, Rs = L.steeringRadius
        let Ls = L.steeringOuter-L.steeringInner
        let pumpTop = L.vehicle(D3(0,L.apex,-L.shaftSpacing+L.barrelRadius+0.10))
        for side in [-1.0,1.0] {
            let ax = D3(0,0,side)
            func at(_ u: Double) -> D3 { D3(c.x,c.y,side*(L.steeringInner+u)) }
            switch s.type {
            case .clutchAndBrake:
                // Steering clutch inside, its outer drum doubling as the brake drum with a lined band round it.
                let R = s.brakeDrum/2, ub = (0.03+Ls-0.075)/2
                lathe(at(0),ax,[D2(0.04,0),D2(0.12,0),D2(0.12,0.015),D2(R-0.007,0.02),D2(R,0.03),D2(R,Ls-0.075),D2(R*0.66,Ls-0.065),
                                D2(0.05,Ls-0.06)],P.steel,.bareSteel,sides:28)
                for i in 0..<12 {
                    let a = Double(i)/12*2 * .pi
                    box(centre:at(0.035)+D3(R*sin(a),R*cos(a),0)*1.005,size:D3(0.02,0.02,0.012),P.steel,.bareSteel)
                }
                brake(at(ub),side:side,radius:R,width:max(0.04,Ls-0.125),band:true)
            case .controlledDifferential,.doubleDifferential,.tripleDifferential:
                // Differential cage near the barrel, the steering brake drum housed outboard of it.
                let d0 = 0.40*Ls
                lathe(at(0),ax,[D2(0.04,0),D2(0.17,0),D2(0.17,0.012),D2(0.15,0.014),D2(0.15,d0-0.03),D2(Rs-0.012,d0),D2(Rs,d0+0.012),
                                D2(Rs,Ls-0.075),D2(Rs*0.6,Ls-0.065),D2(0.05,Ls-0.06)],P.paint,.paintedSteel,sides:28)
                boltRing(at(d0+0.012),axis:-ax,radius:Rs-0.012,count:12)
                brake(at((d0+0.012+Ls-0.075)/2),side:side,radius:Rs,width:0,band:false)
                if s.type != .controlledDifferential {
                    // The steering drive comes over the barrel and drops into each unit through a gear case.
                    let y = c.y+max(L.barrelRadius,0.15)+0.06, zEnd = L.steeringInner+0.30*Ls
                    box(D3(c.x-0.07,c.y+0.12,side*(L.steeringInner+0.10*Ls)),D3(c.x+0.07,y+0.045,side*zEnd),P.paint,.paintedSteel)
                    cylinder(D3(c.x,y,0),D3(c.x,y,side*(L.steeringInner+0.10*Ls)),0.03,P.machined,.polishedSteel,sides:10)
                }
            case .hydrostatic:
                // A hydraulic motor on each side, fed by the pump on the barrel.
                let R = Rs
                lathe(at(0),ax,[D2(0.04,0),D2(0.13,0),D2(0.13,0.015),D2(R-0.01,0.03),D2(R,0.045),D2(R,Ls-0.08),D2(R*0.7,Ls-0.065),
                                D2(0.05,Ls-0.06)],P.steel,.bareSteel,sides:24)
                for i in 0..<4 {
                    let u = 0.06+Double(i)*(Ls-0.16)/3
                    lathe(at(u),ax,[D2(R,-0.004),D2(R+0.012,-0.004),D2(R+0.012,0.004),D2(R,0.004)],P.steel,.bareSteel,sides:24)
                }
                let port = at(0.45*Ls)+D3(0,R+0.02,0)
                box(centre:port,size:D3(0.11,0.05,0.08),P.steel,.bareSteel)
                for dx in [-0.03,0.03] {
                    let from = port+D3(dx,0.025,0)
                    let to = D3(pumpTop.x+dx,pumpTop.y-0.05,side*0.10)
                    pipe(Self.fillet([from,from+D3(0,0.08,0),D3(to.x,from.y+0.08,to.z+side*0.06),to],0.05),0.014,DrivetrainMesh.hose,.rubber,sides:8)
                }
            }
            // Output stub and flange to the coupling.
            cylinder(at(Ls-0.065),at(Ls-0.02),0.045,P.machined,.polishedSteel,sides:12)
            cylinder(at(Ls-0.02),at(Ls),0.095,P.steel,.bareSteel,sides:16)
            boltRing(at(Ls),axis:ax,radius:0.07,count:6)
        }
        switch s.type {
        case .doubleDifferential,.tripleDifferential:
            // The steering drive's own gear case on top of the barrel; a triple differential takes it from the gearbox input.
            let y = c.y+max(L.barrelRadius,0.15)+0.06
            box(centre:D3(c.x,y,0),size:D3(0.20,0.11,0.18),P.paint,.paintedSteel)
            boltRing(D3(c.x,y+0.055,0),axis:D3(0,1,0),radius:0.07,count:6)
            if s.type == .tripleDifferential {
                let from = D3(c.x-L.direction*0.10,y,0), to = L.vehicle(D3(0,L.caseRear+0.02,L.caseTop-0.06*L.k))
                cylinder(from,to,0.028,P.machined,.polishedSteel,sides:10)
                cylinder(to,to+L.direction*D3(0.03,0,0),0.05,P.paint,.paintedSteel,sides:12)
            }
            steeringControl = D3(c.x-L.direction*0.10,y,0)
        case .hydrostatic:
            // Variable-displacement pump on the barrel, driven off the gearbox input; the wheel tilts its swash plate.
            let centre = L.vehicle(D3(0,L.apex,-L.shaftSpacing+L.barrelRadius+0.05))
            box(centre:centre,size:D3(0.18,0.10,0.22),P.paint,.paintedSteel)
            lathe(centre+D3(-L.direction*0.09,0,0),D3(-L.direction,0,0),[D2(0.07,0),D2(0.07,0.06),D2(0.04,0.08)],P.paint,.paintedSteel,sides:16)
            cylinder(centre+D3(-L.direction*0.17,0,0),L.vehicle(D3(0,L.caseRear+0.02,-L.shaftSpacing+L.barrelRadius+0.05)),0.025,P.machined,.polishedSteel,sides:10)
            cylinder(centre+D3(0,0.05,0),centre+D3(0,0.09,0),0.012,P.machined,.polishedSteel,sides:8)
            steeringControl = centre+D3(0,0.09,0)
        default: break
        }
    }

    /// Steering brake: a lined band round an open drum, anchored to the floor, or a lever on a closed drum housing.
    mutating func brake(_ c: D3,side: Double,radius R: Double,width: Double,band open: Bool) {
        if open {
            band(c,radius:R+0.002,width:width,thick:0.008,from:-150,to:150,DrivetrainMesh.lining,.paintedSteel)
            let anchorTop = c.y-R-0.01
            if anchorTop > floorY+0.012 {
                box(D3(c.x-0.03,floorY,c.z-0.025),D3(c.x+0.03,anchorTop,c.z+0.025),P.paint,.paintedSteel)
                box(D3(c.x-0.07,floorY,c.z-0.04),D3(c.x+0.07,floorY+0.012,c.z+0.04),P.darkPaint,.paintedSteel)
            }
        }
        box(centre:c+D3(0,R+0.022,0),size:D3(0.07,0.034,0.05),P.paint,.paintedSteel)
        pipe([c+D3(0,R+0.03,0),c+D3(0,R+0.125,0)],0.012,P.paint,.paintedSteel,sides:6)
        let top = c+D3(0,R+0.125,0)
        cylinder(top-D3(0,0,0.022),top+D3(0,0,0.022),0.013,P.machined,.polishedSteel,sides:8)
        leverTops.append(top)
    }

    // MARK: Final drives, in vehicle space

    mutating func finalDrives() {
        gearboxSpace = false
        let f = d.powertrain.finalDrive, r = L.finalRadii, input = L.finalInput, output = L.finalOutput
        func outline(_ grow: Double) -> [D2] {
            var pts = Self.circle(input,r.x+grow,20)+Self.circle(output,r.y+grow,28)
            if let m = L.finalMiddle { pts += Self.circle(m,r.z+grow,24) }
            return Self.convexHull(pts)
        }
        let body = outline(0), lip = outline(0.012)
        let centre = body.reduce(D2(0,0),+)/Double(body.count)
        for side in [-1.0,1.0] {
            let z0 = side*L.finalInner, z1 = side*L.finalOuter, zm = side*(L.finalInner+f.thickness*0.55)
            prism(body,z0,z1,P.paint,.paintedSteel) { p,z in D3(p.x,p.y,z) }
            // The casting splits along a bolted flange.
            prism(lip,zm-side*0.009,zm+side*0.009,P.paint,.paintedSteel) { p,z in D3(p.x,p.y,z) }
            for (i,p) in lip.enumerated() where i % 3 == 0 {
                let q = p+(centre-p)*(0.006/max(0.01,simd_distance(p,centre)))
                bolt(D3(q.x,q.y,zm-side*0.009),D3(0,0,-side))
            }
            switch f.type {
            case .epicyclic:
                // The planetary carrier's housing bulges from the inner face round the output.
                lathe(D3(output.x,output.y,z0),D3(0,0,-side),[D2(r.y-0.01,0),D2(r.y-0.03,0.035),D2(r.y*0.55,0.05),D2(0,0.05)],P.paint,.paintedSteel,sides:24)
            case .chain:
                // Tensioner boss halfway along the run.
                let t = (input+output)/2
                cylinder(D3(t.x,t.y,z0),D3(t.x,t.y,z0-side*0.03),0.035,P.paint,.paintedSteel,sides:10)
                bolt(D3(t.x,t.y,z0-side*0.03),D3(0,0,-side),r:0.012,h:0.012)
            case .spur:
                // Inspection cover over the middle gear, or over the big gear on a single stage.
                let m = L.finalMiddle ?? output, rc = (L.finalMiddle == nil ? r.y : r.z)*0.55
                cylinder(D3(m.x,m.y,z0),D3(m.x,m.y,z0-side*0.012),rc,P.accent,.paintedSteel,sides:16)
                boltRing(D3(m.x,m.y,z0-side*0.012),axis:D3(0,0,-side),radius:rc-0.018,count:8)
            }
            // Input: a bearing boss on the inner face and the coupling from the steering unit's flange.
            let zi = side*L.finalInner, boss = zi-side*0.025
            cylinder(D3(input.x,input.y,zi),D3(input.x,input.y,boss),0.075,P.paint,.paintedSteel,sides:16)
            let link = side<0 ? ShaftLink.left:.right
            if L.setback>0 {
                // Right-angle take-offs turn the transverse output onto a longitudinal side shaft: the steering unit's when
                // it is fitted, and always the final drive's.
                let run=L.shaft(link)
                var takeOffs=[(run.end,-L.direction,boss)]
                if L.fitted.contains(.steering) { takeOffs.append((run.start,L.direction,side*L.steeringOuter)) }
                for (port,sign,flangeZ) in takeOffs {
                    let c=port-D3(sign*0.06,0,0)
                    let face=D3(c.x,c.y,flangeZ)
                    cylinder(face,c,0.054,P.steel,.bareSteel,sides:12)
                    box(centre:c,size:D3(0.112,0.104,0.055),P.darkPaint,.paintedSteel)
                    cylinder(c,port,0.047,P.steel,.bareSteel,sides:12)
                }
            } else if L.connected.contains(link) && L.finalInner-0.045 > L.steeringOuter+0.005 {
                cylinder(D3(input.x,input.y,side*L.steeringOuter),D3(input.x,input.y,boss),0.04,P.machined,.polishedSteel,sides:12)
                cylinder(D3(input.x,input.y,boss-side*0.02),D3(input.x,input.y,boss),0.09,P.steel,.bareSteel,sides:16)
                boltRing(D3(input.x,input.y,boss-side*0.02),axis:D3(0,0,-side),radius:0.068,count:6)
            }
            // Output: a collar through the hull side and the shaft out to the sprocket hub's flange.
            let skin = side*(L.hullSkin+0.012), hub = side*L.hubInner, flange = side*(L.hubInner-0.016)
            cylinder(D3(output.x,output.y,z1),D3(output.x,output.y,skin),0.10,P.paint,.paintedSteel,sides:20)
            boltRing(D3(output.x,output.y,skin),axis:D3(0,0,side),radius:0.085,count:8)
            if abs(flange) > abs(skin) {
                cylinder(D3(output.x,output.y,skin),D3(output.x,output.y,flange),0.065,P.machined,.polishedSteel,sides:16)
            }
            cylinder(D3(output.x,output.y,flange),D3(output.x,output.y,hub),0.11,P.steel,.bareSteel,sides:18)
            boltRing(D3(output.x,output.y,flange),axis:D3(0,0,-side),radius:0.088,count:8)
        }
    }

    // MARK: Driver's controls, in vehicle space

    mutating func driverControls() {
        gearboxSpace = false
        let dr = L.driver, hip = dr.seat.position, zd = hip.z, pan = floorY+dr.seatPan, dir = L.direction

        // Seat: a cushioned pan on a pedestal, the back raked behind the hip.
        box(D3(hip.x-0.06,floorY,zd-0.07),D3(hip.x+0.06,pan-0.05,zd+0.07),P.darkPaint,.paintedSteel)
        box(D3(hip.x-0.14,floorY,zd-0.16),D3(hip.x+0.14,floorY+0.012,zd+0.16),P.darkPaint,.paintedSteel)
        box(D3(hip.x-0.16,pan-0.05,zd-0.21),D3(hip.x+0.24,pan-0.025,zd+0.21),P.darkPaint,.paintedSteel)
        box(D3(hip.x-0.15,pan-0.025,zd-0.20),D3(hip.x+0.22,pan+0.03,zd+0.20),DrivetrainMesh.leather,.paintedSteel)
        let rake = simd_normalize(D3(-0.26,1,0)), across = D3(0,0,1), out = simd_cross(rake,across)
        orientedBox(centre:D3(hip.x-0.21,pan+0.29,zd),axes:(rake,across,out),half:D3(0.25,0.19,0.025),DrivetrainMesh.leather,.paintedSteel)
        orientedBox(centre:D3(hip.x-0.245,pan+0.28,zd),axes:(rake,across,out),half:D3(0.25,0.18,0.012),P.darkPaint,.paintedSteel)

        // Pedals on a floor bracket ahead of the driver's feet.
        var pedals: [DriverStation.Frame] = [dr.brakePedal,dr.throttlePedal]
        if let c = dr.clutchPedal { pedals.insert(c,at:0) }
        let bracketX = pedals[0].position.x+0.10
        box(D3(bracketX-0.03,floorY,zd-0.20),D3(bracketX+0.03,floorY+0.05,zd+0.18),P.darkPaint,.paintedSteel)
        cylinder(D3(bracketX,floorY+0.035,zd-0.19),D3(bracketX,floorY+0.035,zd+0.17),0.012,P.machined,.polishedSteel,sides:8)
        for f in pedals {
            let across = simd_normalize(simd_cross(f.forward,f.up))
            orientedBox(centre:f.position,axes:(f.up,across,f.forward),half:D3(0.055,0.04,0.008),P.dark,.blackenedSteel)
            pipe([f.position+f.forward*0.008,D3(bracketX,floorY+0.035,f.position.z)],0.010,P.steel,.bareSteel,sides:6)
        }

        // Steering levers, or a wheel on a raked column. Rods run forward low down: beside the gearbox when the driver sits
        // next to it, along the hull side when the engine is in the way, then inboard and up to what they work.
        let run = dir > 0 ? -(L.caseHalf+0.045) : -(L.hullInside-0.06), inboard = -(L.caseHalf+0.045), rodY = floorY+0.13
        let xa = L.cross.x-dir*(L.steeringRadius+0.04)
        if dr.controls == .levers {
            let pivotX = dr.leftGrip.position.x+0.10, pivotY = rodY
            box(D3(pivotX-0.04,floorY,dr.leftGrip.position.z-0.03),D3(pivotX+0.04,floorY+0.04,dr.rightGrip.position.z+0.03),P.darkPaint,.paintedSteel)
            cylinder(D3(pivotX,pivotY,dr.leftGrip.position.z-0.03),D3(pivotX,pivotY,dr.rightGrip.position.z+0.03),0.016,P.machined,.polishedSteel,sides:8)
            for (i,g) in [dr.leftGrip,dr.rightGrip].enumerated() {
                let p = g.position
                pipe([D3(pivotX,pivotY,p.z),p],0.013,P.paint,.paintedSteel,sides:6)
                cylinder(p-D3(0,0.02,0),p+D3(0,0.10,0),0.019,P.rubber,.rubber,sides:8)
                // A crank below the pivot pulls the rod to the brake lever on that side.
                guard i < leverTops.count else { continue }
                // The left rod runs outboard of the right so the two never cross on their way to the units.
                let crank = D3(pivotX+0.06,rodY,p.z), top = leverTops[i]
                let z = (i == 0 ? -0.02 : 0)+inboard, zRun = run+(i == 0 ? -0.02 : 0)*(dir > 0 ? 1 : -1)
                rod([crank,D3(crank.x,rodY,zRun),D3(xa,rodY,zRun),D3(xa,rodY,z),D3(xa,top.y,z),D3(top.x,top.y,z),top])
            }
        } else {
            let hub = (dr.leftGrip.position+dr.rightGrip.position)/2
            let axis = simd_normalize(D3(-0.55,0.84,0)), (u,w) = Self.frame(axis)
            let rim = (0..<24).map { i -> D3 in let a = Double(i)/24*2 * .pi; return hub+0.19*(cos(a)*u+sin(a)*w) }
            pipe(rim,0.014,P.dark,.blackenedSteel,sides:6,closed:true)
            for a in [0.0,2.1,4.2] { pipe([hub,hub+0.185*(cos(a)*u+sin(a)*w)],0.008,P.steel,.bareSteel,sides:5) }
            cylinder(hub-axis*0.02,hub+axis*0.02,0.035,P.dark,.blackenedSteel,sides:10)
            let foot = D3(hub.x+0.33,floorY+0.10,hub.z)
            cylinder(hub,hub-axis*simd_distance(hub,foot)*0.98,0.022,P.paint,.paintedSteel,sides:8)
            let box0 = hub-axis*simd_distance(hub,foot)
            box(centre:box0,size:D3(0.12,0.10,0.10),P.paint,.paintedSteel)
            if let control = steeringControl {
                let start = box0+D3(0.06,-0.03,0)
                rod([start,D3(start.x,rodY,start.z),D3(start.x,rodY,run),D3(xa,rodY,run),D3(xa,rodY,inboard),D3(xa,control.y,inboard),
                     D3(control.x,control.y,inboard),control])
            }
        }

        // The gear lever: on the gearbox itself, or a remote lever by the hull side with rods to the gearbox.
        if dr.remoteGearLever && L.fitted.contains(.gearbox) {
            let knob = dr.gearKnob.position, base = D3(knob.x,floorY+0.05,knob.z)
            box(D3(base.x-0.05,floorY,base.z-0.04),D3(base.x+0.05,floorY+0.06,base.z+0.04),P.darkPaint,.paintedSteel)
            box(centre:D3(knob.x,knob.y-0.22,knob.z),size:D3(0.16,0.01,0.07),P.darkPaint,.paintedSteel)
            cylinder(base,knob,0.011,P.machined,.polishedSteel,sides:8)
            lathe(knob-D3(0,0.02,0),D3(0,1,0),[D2(0,-0.01),D2(0.022,-0.004),D2(0.03,0.02),D2(0.022,0.044),D2(0,0.05)],P.dark,.blackenedSteel,sides:12)
            let stub = L.vehicle(D3(0,L.shifterY,L.caseTop+0.018+0.17))
            let z = dir > 0 ? -(L.caseHalf+0.095) : -(L.hullInside-0.10)
            rod([base+D3(0,0.03,0),D3(base.x,floorY+0.08,z),D3(stub.x,floorY+0.08,z),D3(stub.x,stub.y,z),stub])
        }
    }

    // MARK: Propeller shaft, in vehicle space

    mutating func routedShaft(_ run:ShaftRun) {
        let r=run.radius, points=run.points
        let portAxis=D3(run.end.x>=run.start.x ? 1:-1,0,0)
        for (end,axis) in [(run.start,portAxis),(run.end,-portAxis)] {
            cylinder(end,end+axis*r*0.32,r*1.62,P.steel,.bareSteel,sides:14)
            boltRing(end+axis*r*0.32,axis:axis,radius:r*1.25,count:6,r:r*0.13,h:r*0.12)
        }
        for i in 0..<points.count-1 {
            let a=points[i], b=points[i+1], length=simd_distance(a,b)
            guard length>0.001 else {continue}
            let axis=(b-a)/length, reach=min(r*0.73,length*0.18)
            cylinder(a+axis*reach,b-axis*reach,r,P.darkPaint,.paintedSteel,sides:14)
            let sleeve=min(r*2.3,length*0.25)
            cylinder(b-axis*(reach+sleeve),b-axis*reach,r*1.14,P.steel,.bareSteel,sides:14)
            // The two yokes on either side of a pivot meet at a shared journal.
            for (center,toward,turned) in [(a,axis,false),(b,-axis,true)] {
                let (u,w)=Self.frame(toward), arm=turned ? u:w, across=turned ? w:u
                for s in [-1.0,1.0] {
                    orientedBox(centre:center+toward*reach*0.54+arm*s*r*0.7,axes:(toward,arm,across),
                                half:D3(reach*0.58,r*0.17,r*0.38),P.steel,.bareSteel)
                }
                cylinder(center-arm*r*0.94,center+arm*r*0.94,r*0.26,P.machined,.polishedSteel,sides:8)
            }
            if i+1<points.count-1 {
                let c=b-axis*(reach+sleeve*0.58)
                cylinder(c-axis*r*0.30,c+axis*r*0.30,r*1.38,P.darkPaint,.paintedSteel,sides:14)
                let bottom=floorY+0.012, top=c.y-r*0.9
                if top>bottom {
                    box(centre:D3(c.x,(bottom+top)/2,c.z),size:D3(r*0.75,top-bottom,r*1.15),P.darkPaint,.paintedSteel)
                    box(centre:D3(c.x,bottom,c.z),size:D3(r*2.0,0.014,r*3.3),P.darkPaint,.paintedSteel)
                }
            }
        }
    }

    mutating func propellerShaft() {
        gearboxSpace = false
        let a = L.engineOutput, b = L.gearboxInput, length = simd_distance(a,b)
        guard length > 0.05 else { return }
        let axis = (b-a)/length, r = DrivetrainLayout.shaftRadius
        let (u,w) = Self.frame(axis)
        // Companion flanges on the engine and gearbox, a universal joint inside each end and the tube between.
        for (end,inward) in [(a,axis),(b,-axis)] {
            cylinder(end,end+inward*0.014,0.08,P.steel,.bareSteel,sides:14)
            boltRing(end+inward*0.014,axis:inward,radius:0.06,count:6)
            let joint = end+inward*0.07
            for s in [-1.0,1.0] {
                orientedBox(centre:end+inward*0.04+u*s*0.045,axes:(inward,u,w),half:D3(0.028,0.008,0.022),P.steel,.bareSteel)
                orientedBox(centre:joint+inward*0.03+w*s*0.045,axes:(inward,w,u),half:D3(0.028,0.008,0.022),P.steel,.bareSteel)
            }
            cylinder(joint-u*0.05,joint+u*0.05,0.012,P.machined,.polishedSteel,sides:8)
            cylinder(joint-w*0.05,joint+w*0.05,0.012,P.machined,.polishedSteel,sides:8)
        }
        let t0 = a+axis*0.13, t1 = b-axis*0.13
        guard simd_dot(t1-t0,axis) > 0 else { return }
        cylinder(t0,t1,r,P.darkPaint,.paintedSteel,sides:14)
        // Sliding spline sleeve near the gearbox end takes up the length as the hull flexes.
        let sleeve = min(0.16,simd_distance(t0,t1)*0.3)
        cylinder(t1-axis*sleeve,t1,r+0.012,P.steel,.bareSteel,sides:14)
        cylinder(a+axis*0.10,t0,0.032,P.machined,.polishedSteel,sides:10)
        cylinder(t1,b-axis*0.10,0.032,P.machined,.polishedSteel,sides:10)
    }
}
