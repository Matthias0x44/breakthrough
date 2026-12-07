import Foundation
import simd
import BTCore

private func plate(_ rear: Float,_ front: Float,_ width: Float,_ y: Float,_ cut: Float,_ z: Float = 0) -> [V3] {
    [V3(rear+cut,y,-width),V3(front-cut,y,-width),V3(front,y,-width+cut),
     V3(front,y,width-cut),V3(front-cut,y,width),V3(rear+cut,y,width),
     V3(rear,y,width-cut),V3(rear,y,-width+cut)].map { $0+V3(0,0,z) }
}
private let green = V3(0.142,0.184,0.151), dark = V3(0.075,0.103,0.091)
private let steel = V3(0.172,0.189,0.174), tire = V3(0.054,0.062,0.062)
private let track = V3(0.101,0.113,0.111), pale = V3(0.54,0.55,0.46)

/// How the articulated parts are set for one frame.
public struct VehiclePose {
    /// Turret traverse in radians. Positive turns anticlockwise seen from above, towards the left side.
    public var turretYaw: Float
    /// Gun elevation in radians relative to the turret. Positive raises the muzzle.
    public var gunPitch: Float
    /// Metres each track has run, left (−z) then right (+z). Positive moves the vehicle forward (+x).
    public var trackTravel: SIMD2<Double>
    public init(turretYaw: Float = 0, gunPitch: Float = 0, trackTravel: SIMD2<Double> = .zero) {
        self.turretYaw = turretYaw; self.gunPitch = gunPitch; self.trackTravel = trackTravel
    }
}

/// The hand-built reference tank, split into articulated parts on a scene graph.
/// It stands in for a compiled player design until the designer exists.
/// Vehicle space has +x forward, +y up and +z to the right; the origin is on the ground under the hull centre.
public struct ReferenceVehicle {
    /// Point on the hull roof where the turret's vertical traverse axis meets the ring.
    public static let turretPivot = V3(0.04,1.93,0)
    /// Point on the horizontal trunnion axis through the mantlet.
    public static let gunPivot = V3(1.15,2.36,0)
    public static let gunElevation: ClosedRange<Float> = (-8 * .pi/180)...(20 * .pi/180)
    /// Lateral offset of each track's centre line, left then right.
    public static let trackOffsets: [Float] = [-1.33,1.33]
    static let nominalShoePitch: Float = 0.205

    public private(set) var graph = SceneGraph()
    public let trackPath: TrackPath
    public let shoePitch: Float
    public let shoesPerTrack: Int
    private let root: Int, turret: Int, gun: Int
    private struct Wheel { let node: Int; let center: V3; let radius: Float; let track: Int }
    private let wheels: [Wheel]
    private let shoes: [[Int]]

    public init(library: inout MeshLibrary) {
        // The shoe centre line wraps idler and sprocket circles at each end. Both sides share it.
        let path = TrackPath(wrapping:[.init(center:SIMD2(-2.47,0.64),radius:0.60),.init(center:SIMD2(2.47,0.64),radius:0.60)])
        let count = max(8,Int((path.length/Self.nominalShoePitch).rounded()))
        let pitch = path.length/Float(count)
        trackPath = path; shoePitch = pitch; shoesPerTrack = count

        var g = SceneGraph()
        root = g.add("vehicle")
        let hull = g.add("hull",parent:root,mesh:library.add(Self.hullMesh()))
        turret = g.add("turret",parent:hull,local:.translation(Self.turretPivot),
                       mesh:library.add(Self.turretMesh().translated(by:-Self.turretPivot)),materialOrigin:Self.turretPivot)
        gun = g.add("gun",parent:turret,local:.translation(Self.gunPivot-Self.turretPivot),
                    mesh:library.add(Self.gunMesh().translated(by:-Self.gunPivot)),materialOrigin:Self.gunPivot)
        let shoeMesh = library.add(Self.shoeMesh(pitch:pitch))
        var wheels: [Wheel] = [], shoes: [[Int]] = []
        for (t,z) in Self.trackOffsets.enumerated() {
            let side: Float = z<0 ? -1 : 1, label = z<0 ? "L" : "R"
            // End wheels ride higher and act as sprocket and idler; the five between carry the hull.
            var wheelMeshes: [Float: MeshID] = [:]
            for i in 0..<7 {
                let end = abs(i-3)==3, radius: Float = end ? 0.48 : 0.485
                let center = V3(Float(i-3)*0.812, end ? 0.65 : 0.55, z)
                let mesh = wheelMeshes[radius] ?? library.add(Self.wheelMesh(radius:radius,side:side))
                wheelMeshes[radius] = mesh
                let node = g.add("wheel \(label)\(i+1)",parent:hull,local:.translation(center),mesh:mesh,materialOrigin:center)
                wheels.append(Wheel(node:node,center:center,radius:radius,track:t))
            }
            shoes.append((0..<count).map { k in
                let rest = Self.shoePlacement(path,pitch:pitch,arc:Float(k)*pitch,z:z)
                return g.add("shoe \(label)\(k+1)",parent:hull,local:rest,mesh:shoeMesh,materialOrigin:rest.origin)
            })
        }
        self.wheels = wheels; self.shoes = shoes
        graph = g
    }

    /// Sets every articulated part from `pose` and places the whole vehicle in the world.
    public mutating func apply(_ pose: VehiclePose, placement: M4 = .identity) {
        graph.setLocal(root,placement)
        graph.setLocal(turret,M4.translation(Self.turretPivot) * M4.rotation(pose.turretYaw,axis:up))
        graph.setLocal(gun,M4.translation(Self.gunPivot-Self.turretPivot) * M4.rotation(pose.gunPitch,axis:V3(0,0,1)))
        for w in wheels {
            // Rolling forward turns the wheel clockwise seen from +z. Wrap in Double so long runs keep precision.
            let turn = (pose.trackTravel[w.track]/Double(w.radius)).truncatingRemainder(dividingBy:2 * .pi)
            graph.setLocal(w.node,M4.translation(w.center) * M4.rotation(-Float(turn),axis:V3(0,0,1)))
        }
        for (t,nodes) in shoes.enumerated() {
            // Moving forward, the belt runs clockwise seen from +z, against increasing arc length.
            let run = Float(pose.trackTravel[t].truncatingRemainder(dividingBy:Double(trackPath.length)))
            for (k,node) in nodes.enumerated() {
                graph.setLocal(node,Self.shoePlacement(trackPath,pitch:shoePitch,arc:Float(k)*shoePitch-run,z:Self.trackOffsets[t]))
            }
        }
        graph.updateWorld()
    }
    public func drawBatches() -> [DrawBatch] { graph.drawBatches() }
    public func worldTransform(of name: String) -> M4? { graph.index(of:name).map { graph.world[$0] } }

    /// A shoe spans the chord between two pin points one pitch apart, so neighbours share pins round the wheels.
    static func shoePlacement(_ path: TrackPath,pitch: Float,arc: Float,z: Float) -> M4 {
        let a = path.point(at:arc), b = path.point(at:arc+pitch), mid = (a+b)*0.5, d = b-a
        return M4.translation(V3(mid.x,mid.y,z)) * M4.rotation(atan2(d.y,d.x),axis:V3(0,0,1))
    }

    // MARK: Part meshes, modelled in vehicle space and moved to their pivots by the caller.

    static func shoeMesh(pitch: Float) -> Mesh {
        // Local +x runs along the belt and +y points towards the wheels.
        var m = Mesh()
        let a = V3(-pitch/2,0,0), b = V3(pitch/2,0,0), h = V3(0,0,0.28), inward = V3(0,0.082,0)
        m.quad(a-h,b-h,b+h,a+h,track,.rubber)
        m.quad(a+h,b+h,b+h+inward,a+h+inward,dark,.trackSteel)
        m.box(.zero,V3(pitch*0.93,0.082,0.59),track,.trackSteel)
        // Grousers on the ground side are polished by contact.
        m.box(-inward*0.47,V3(0.041,0.055,0.53),steel*0.77,.polishedSteel)
        return m
    }

    static func wheelMesh(radius r: Float,side: Float) -> Mesh {
        var m = Mesh()
        let p = V3.zero, d = V3(0,0,side)
        m.tube(p-d*0.23,p+d*0.21,r,r,tire,.rubber,16)
        m.tube(p+d*0.20,p+d*0.239,r*0.83,r*0.79,green,.metal,14)
        m.tube(p+d*0.24,p+d*0.265,r*0.57,r*0.48,dark,.metal,12)
        m.tube(p+d*0.264,p+d*0.30,0.145,0.11,steel,.bareSteel,10)
        for j in 0..<6 {
            let a = Float(j)*(.pi/3), q = p+V3(0.285*cos(a),0.285*sin(a),0)
            m.tube(q+d*0.24,q+d*0.251,0.035,0.033,tire,.bareSteel,5)
        }
        return m
    }

    static func hullMesh() -> Mesh {
        var m = Mesh()
        for side: Float in [-1,1] {
            let z = side*1.33
            m.loft([plate(-3.05,3.02,0.37,1.27,0.12,z),plate(-3.18,3.12,0.39,1.38,0.15,z)],green)
            // Suspended side plates sit outboard of the return run.
            for panel in 0..<4 {
                let x = -2.42+Float(panel)*1.17, outer = side*1.705
                let y: Float = panel==3 ? 1.00 : 0.93
                let a = V3(x-0.54,1.32,outer), b = V3(x+0.58,1.32,outer)
                let c = V3(x+0.48,y,outer+side*0.018), d = V3(x-0.50,y-0.04,outer+side*0.018)
                let normalColor = green*(0.80+Float(panel%3)*0.047)
                if side>0 {m.quad(d,c,b,a,normalColor,.metal)} else {m.quad(a,b,c,d,normalColor,.metal)}
                for dx: Float in [-0.38,0.39] {
                    let pin = V3(x+dx,1.25,outer)
                    m.tube(pin,pin+V3(0,0,side*0.026),0.027,0.026,steel,.bareSteel,6)
                }
            }
            let head = V3(2.32,1.66,side*1.08)
            m.tube(head-V3(0.12,0,0),head,0.122,0.132,dark,.metal,10)
            m.tube(head,head+V3(0.012,0,0),0.103,0.101,V3(0.36,0.40,0.36),.glass,10)
            for dz: Float in [-0.15,0.15] {
                let foot = head+V3(-0.06,-0.20,dz)
                m.line(foot,foot+V3(0,0.32,0),0.022,steel)
                m.line(foot+V3(0,0.32,0),foot+V3(0.22,0.23,0),0.022,steel)
                m.line(foot+V3(0.22,0.23,0),foot+V3(0.22,0,0),0.022,steel)
            }
            for j in 0..<3 {
                let x = -2.44+Float(j)*0.91
                m.box(V3(x,1.53,z),V3(0.84,0.31,0.58),green*0.92)
                m.box(V3(x,1.70,z),V3(0.87,0.055,0.60),steel*0.81)
                m.box(V3(x,1.55,z+side*0.30),V3(0.075,0.12,0.024),dark,.bareSteel)
            }
            for x: Float in [1.6,2.55] {
                m.line(V3(x,1.43,z+side*0.26),V3(x,1.58,z+side*0.26),0.022,steel)
            }
            m.line(V3(1.6,1.58,z+side*0.26),V3(2.55,1.58,z+side*0.26),0.025,steel)
        }
        m.loft([plate(-2.65,2.60,1.05,0.44,0.24),plate(-3.03,3.12,1.27,1.29,0.21),plate(-2.83,1.84,1.19,1.80,0.17)],green)
        for j in 0..<12 { m.box(V3(-2.67+Float(j)*0.092,1.825,0),V3(0.053,0.045,1.46),dark) }
        m.tube(V3(0.04,1.80,0),V3(0.04,1.93,0),1.02,1.02,dark,.metal,16)
        return m
    }

    static func turretMesh() -> Mesh {
        var m = Mesh()
        // Unequal turret rings form the bustle, cast cheeks and sloping roof.
        m.loft([plate(-1.59,1.19,0.91,1.91,0.31),plate(-1.72,1.38,1.025,2.10,0.35),
                plate(-1.58,1.08,0.94,2.67,0.37),plate(-1.32,0.86,0.69,2.83,0.33)],green*1.05,.castArmor)
        m.tube(V3(-0.62,2.81,0.27),V3(-0.62,3.00,0.27),0.44,0.40,dark,.metal,12)
        m.tube(V3(-0.62,3.00,0.27),V3(-0.62,3.07,0.27),0.43,0.39,green,.metal,12)
        for i in 0..<7 {
            let t = Float(i)*2 * .pi/7
            m.box(V3(-0.62+0.39*cos(t),2.95,0.27+0.39*sin(t)),V3(0.12,0.05,0.09),tire)
        }
        m.box(V3(0.39,2.89,-0.25),V3(0.42,0.19,0.30),dark)
        m.box(V3(0.609,2.90,-0.25),V3(0.023,0.097,0.22),V3(0.09,0.21,0.23),.glass)
        m.tube(V3(-0.81,2.82,-0.48),V3(-0.81,3.02,-0.48),0.09,0.045,dark)
        m.line(V3(-0.81,3,-0.48),V3(-0.86,4.08,-0.48),0.016,steel)
        m.line(V3(-0.86,4.08,-0.48),V3(-0.99,5.17,-0.46),0.010,steel)
        // Registration panel and a split recognition band on the side of the turret.
        m.box(V3(-0.44,2.37,1.003),V3(0.83,0.39,0.061),green*0.91,.turretPlate)
        for x: Float in [0.35,0.47] {
            m.quad(V3(x,2.12,1.027),V3(x+0.068,2.12,1.027),V3(x+0.068,2.64,0.948),V3(x,2.64,0.948),pale*0.78,.enamel)
        }
        for side: Float in [-1,1] {
            for x: Float in [-1.18,0.54] {
                let a = V3(x,2.65,side*0.90), b = a+V3(0,0.082,side*0.09)
                m.line(a,b,0.023,steel,.bareSteel);m.line(b,b+V3(0.34,0,0),0.023,steel,.bareSteel)
                m.line(b+V3(0.34,0,0),a+V3(0.34,0,0),0.023,steel,.bareSteel)
            }
        }
        // A rear stowage basket and tied-down canvas roll.
        m.tube(V3(-1.82,2.37,-0.60),V3(-1.82,2.37,0.60),0.19,0.19,V3(0.226,0.227,0.162),.canvas,9)
        for z: Float in [-0.58,-0.30,0.30,0.58] {
            m.line(V3(-1.58,2.01,z),V3(-2.03,2.03,z),0.03,steel)
            m.line(V3(-2.03,2.03,z),V3(-2.03,2.48,z),0.028,steel)
        }
        m.line(V3(-2.03,2.47,-0.69),V3(-2.03,2.47,0.69),0.032,steel,.bareSteel)
        return m
    }

    static func gunMesh() -> Mesh {
        var m = Mesh()
        m.box(V3(1.15,2.34,0),V3(0.64,0.50,0.76),dark)
        let root = V3(1.39,2.36,0), axis = unit(V3(1,0.043,-0.055))
        func barrel(_ a: Float,_ b: Float,_ r: Float,_ s: Float,_ c: V3, _ surface: Surface = .metal) {
            m.tube(root+axis*a,root+axis*b,r,s,c,surface,12)
        }
        barrel(0,0.68,0.215,0.17,green); barrel(0.68,3.95,0.115,0.089,green*0.95)
        barrel(1.6,2.31,0.15,0.145,dark*1.35); barrel(3.93,4.38,0.12,0.116,steel*0.90,.bareSteel)
        barrel(4.379,4.385,0.088,0.088,tire*0.38)
        return m
    }
}
