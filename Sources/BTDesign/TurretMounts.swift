import Foundation

/// The flat deck available to the ring. The front edge meets the top of the glacis.
public struct RoofDeck {
    public let rear, front, halfWidth, height: Double
    public init(_ h: Hull) {
        let crown = h.form?.crown ?? FormSection()
        let inset = h.form?.grid.map { $0.insets(rows:[$0.rows.count-1]) } ?? (rear:0,front:0,side:0)
        rear = inset.rear*h.length/2 - h.length * 0.46 * crown.rear
        let slope = h.height * 0.46 * tan(min(75,max(0,h.upperGlacis.angle)) * .pi / 180)
        front = (h.length * 0.5 - min(h.length * 0.32,max(0.06,slope))) * crown.front - inset.front*h.length/2
        halfWidth = h.upperWidth * 0.49 * crown.width - inset.side*h.width/2
        height = h.groundClearance+h.height
    }
    public static let rim = 0.06
    public func clampCenter(_ p: SIMD2<Double>, diameter: Double) -> SIMD2<Double> {
        let r = diameter/2 + Self.rim
        return SIMD2(min(front-r,max(rear+r,p.x)),min(halfWidth-r,max(-halfWidth+r,p.y)))
    }
    public func maxDiameter(at p: SIMD2<Double>) -> Double {
        2*(min(p.x-rear,front-p.x,halfWidth-abs(p.y))-Self.rim)
    }
}

public extension TurretRing {
    var center: SIMD2<Double> {
        get { SIMD2(position,lateral) }
        set { position = newValue.x; lateral = newValue.y }
    }
}

public extension VehicleDesign {
    /// The Hull slider reads the widest modelled tub station, including face and edge edits.
    var tubWidth:Double {
        get {2*trackHullHalfWidth}
        set {hull.width *= newValue/max(0.001,2*trackHullHalfWidth)}
    }
    var stockTubWidth: Double {hull.width/2}
    var lowerHullHalfWidth: Double {stockTubWidth*(hull.form?.innerBeltWidth ?? 1)}
    var tubFloorWidth: Double {stockTubWidth*0.88*(hull.form?.foot.width ?? 1)}
    var shoulderFraction: Double {hull.form?.shoulderHeight ?? 0.54}
    var sponsonOverhang: Double {
        get { hull.overhang ?? 0 }
        set { hull.overhang = newValue }
    }
    var shelfHeight: Double {
        get { shoulderFraction*hull.height }
        set { var f=hull.form ?? BodyForm(); f.shoulderHeight=min(0.85,max(0.20,newValue/hull.height)); hull.form=f }
    }
    var mountCount: Int { hasPrimaryMount ? 1+additionalTurrets.count : 0 }
    subscript(mount i: Int) -> Turret {
        get { i == 0 ? turret : additionalTurrets[i-1] }
        set { if i == 0 { turret = newValue } else { additionalTurrets[i-1] = newValue } }
    }
    func maximumDiameter(_ i: Int) -> Double {
        let center = self[mount:i].ring.center
        var d = min(2.6,RoofDeck(hull).maxDiameter(at:center))
        for j in 0..<mountCount where i != j {
            let ring = self[mount:j].ring, delta = ring.center-center
            d = min(d,2*hypot(delta.x,delta.y)-ring.diameter-4*RoofDeck.rim)
        }
        return d
    }
    mutating func resizeMount(_ i: Int,to value: Double) {
        self[mount:i].ring.diameter = min(maximumDiameter(i),max(0.9,value))
    }
    mutating func moveMount(_ i: Int,to proposed: SIMD2<Double>,snap: Double = 0) {
        let ring = self[mount:i].ring, start = ring.center
        var point = proposed
        if abs(point.x) < snap { point.x = 0 }
        if abs(point.y) < snap { point.y = 0 }
        point = RoofDeck(hull).clampCenter(point,diameter:ring.diameter)
        let travel = point-start, length = hypot(travel.x,travel.y)
        guard length > 1e-9 else { return }
        let direction = travel/length
        var allowed = length
        // Stop at first contact, even when one mouse event crosses an entire neighbouring ring.
        for j in 0..<mountCount where i != j {
            let other = self[mount:j].ring, offset = other.center-start
            let along = offset.x*direction.x+offset.y*direction.y
            guard along>0 else { continue }
            let lateral = offset.x*direction.y-offset.y*direction.x
            let gap = (ring.diameter+other.diameter)/2+2*RoofDeck.rim
            if abs(lateral)<gap { allowed = min(allowed,max(0,along-sqrt(gap*gap-lateral*lateral))) }
        }
        self[mount:i].ring.center = allowed == length ? point : start+direction*allowed
    }
    /// Called after a hull edit. Keep all existing openings or reject the edit as a whole.
    mutating func containMounts() -> Bool {
        let deck = RoofDeck(hull)
        for i in 0..<mountCount {
            let diameter = min(self[mount:i].ring.diameter,2*deck.halfWidth-2*RoofDeck.rim,deck.front-deck.rear-2*RoofDeck.rim)
            guard diameter >= 0.9 else { return false }
            self[mount:i].ring.diameter = diameter
            self[mount:i].ring.center = deck.clampCenter(self[mount:i].ring.center,diameter:diameter)
        }
        return (0..<mountCount).allSatisfy { maximumDiameter($0)+1e-7 >= self[mount:$0].ring.diameter }
    }
    mutating func addCutout() -> Bool {
        let deck = RoofDeck(hull)
        var best = 0.0, center = SIMD2<Double>.zero
        for ix in 0...64 { for iz in -12...12 {
            let p = SIMD2(deck.rear+(deck.front-deck.rear)*Double(ix)/64, deck.halfWidth*Double(iz)/12)
            var d = min(1.75,deck.maxDiameter(at:p))
            for j in 0..<mountCount {
                let ring = self[mount:j].ring, v = ring.center-p
                d = min(d,2*hypot(v.x,v.y)-ring.diameter-4*RoofDeck.rim)
            }
            if d>best+1e-7 || (abs(d-best)<1e-7 && abs(p.y)<abs(center.y)) {best=d;center=p}
        }}
        guard best>=0.9 else { return false }
        var mount = Turret()
        mount.ring.center=center; mount.ring.diameter=floor(best*100)/100
        if hasPrimaryMount { additionalTurrets.append(mount) }
        else {
            if deck.maxDiameter(at:.zero) >= mount.ring.diameter { mount.ring.center = .zero }
            turret=mount; hasPrimaryMount=true
        }
        return true
    }
}

public struct SavedTurret: Codable, Identifiable {
    public let id: UUID
    public let name: String
    public let assembly: Turret
    public init(name: String,assembly: Turret) {
        id = UUID(); self.name=name; self.assembly=assembly
    }
}
public struct TurretLibrary {
    public let directory: URL
    public init(directory: URL) { self.directory=directory }
    public func save(_ entry: SavedTurret) throws {
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let url=directory.appendingPathComponent(entry.id.uuidString+".json")
        try JSONEncoder().encode(entry).write(to:url,options:.atomic)
    }
    public func entries() -> [SavedTurret] {
        let urls=(try? FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil)) ?? []
        return urls.filter { $0.pathExtension=="json" }.compactMap {
            try? JSONDecoder().decode(SavedTurret.self,from:Data(contentsOf:$0))
        }.filter { $0.assembly.shell != nil }.sorted { ($0.name,$0.id.uuidString)<($1.name,$1.id.uuidString) }
    }
}
