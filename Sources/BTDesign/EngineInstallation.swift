import Foundation

// The engine in the hull: the room inside the tub, where the engine sits and which way it faces, and whether it fits.

/// An axis-aligned box, in engine or vehicle space.
public struct EngineBox: Equatable {
    public var min: SIMD3<Double>, max: SIMD3<Double>
    public init(_ a: SIMD3<Double>,_ b: SIMD3<Double>) { min = pointwiseMin(a,b); max = pointwiseMax(a,b) }
    public init(points: [SIMD3<Double>],pad: Double = 0) {
        var lo = points[0], hi = points[0]
        for p in points.dropFirst() { lo = pointwiseMin(lo,p); hi = pointwiseMax(hi,p) }
        min = lo-SIMD3(repeating:pad); max = hi+SIMD3(repeating:pad)
    }
}

// MARK: - Placement in the hull

/// The inside of the hull tub as three cross-sections: the floor, the shoulder where the tub meets the track shelves,
/// and the roof. Vehicle space: x forward, y up, z across. Matches the hull the workshop draws.
public struct HullInterior {
    public struct Section { public let y: Double, rear: Double, front: Double, half: Double }
    /// The vehicle body is raised this far above the bench floor, as `BenchVehicle.floor` draws it.
    public static let benchLift = 0.065
    public static let plate = 0.03
    /// The tracks stand this far above the bench floor, as the workshop's track mesh draws them.
    public static let trackLift = 0.051
    public let floor: Section, waistTub: Section, shelf: Section, roof: Section
    private let stations:[Section]
    /// Top of the floor plate.
    public let floorHeight: Double
    public init(_ d: VehicleDesign) {
        let h = d.hull, form = h.form ?? BodyForm()
        let belly = h.groundClearance+Self.benchLift
        let waistY = belly+h.height*d.shoulderFraction
        var plain = h; plain.width=h.upperWidth;plain.overhang=0;plain.form = nil
        let deck = RoofDeck(plain)
        let base = Section(y:belly,rear:h.length*0.44*form.foot.rear,front:h.length*0.42*form.foot.front,half:d.tubFloorWidth)
        let waist = Section(y:waistY,rear:h.length/2*form.belt.rear,front:h.length/2*form.belt.front,half:d.lowerHullHalfWidth)
        let ledge = Section(y:waistY,rear:waist.rear,front:waist.front,half:h.upperWidth/2*form.belt.width)
        let top = Section(y:belly+h.height,rear:-deck.rear*form.crown.rear,front:deck.front*form.crown.front,half:deck.halfWidth*form.crown.width)
        let cage=[base,waist,ledge,top]
        if let grid=form.grid {
            // Interior parts occupy rectangular envelopes. Use the tightest side at
            // each added station so an inward crease cannot disappear between checks.
            let shaped=grid.rows.enumerated().map { i,v -> Section in
                let lo=min(2,Int(v)),a=cage[lo],b=cage[lo+1],t=v-Double(lo)
                let inset=grid.insets(rows:[i])
                return Section(y:a.y+(b.y-a.y)*t,
                               rear:a.rear+(b.rear-a.rear)*t-inset.rear*h.length/2,
                               front:a.front+(b.front-a.front)*t-inset.front*h.length/2,
                               half:a.half+(b.half-a.half)*t-inset.side*h.width/2)
            }
            stations=shaped;floor=shaped[0];roof=shaped.last!
            waistTub=shaped[grid.rows.firstIndex(of:1)!];shelf=shaped[grid.rows.firstIndex(of:2)!]
        } else {
            stations=cage;floor=base;waistTub=waist;shelf=ledge;roof=top
        }
        floorHeight = belly+0.045
    }
    /// Usable interior at a height: how far aft and forward, and how far either side of the centreline.
    public func bounds(at y: Double) -> (rear: Double, front: Double, half: Double) {
        func mix(_ a: Section,_ b: Section) -> (Double,Double,Double) {
            let t = min(1,max(0,(y-a.y)/max(1e-6,b.y-a.y)))
            return (a.rear+(b.rear-a.rear)*t,a.front+(b.front-a.front)*t,a.half+(b.half-a.half)*t)
        }
        let hi=stations.dropFirst().firstIndex(where:{$0.y>=y}) ?? stations.count-1
        let (r,f,w)=mix(stations[hi-1],stations[hi])
        return (-r+Self.plate,f-Self.plate,w-Self.plate)
    }
    /// The tightest bounds anywhere between two heights. Sections vary linearly, so the ends and the shoulder are enough.
    public func bounds(from y0: Double,to y1: Double) -> (rear: Double, front: Double, half: Double) {
        var heights = [y0,y1]
        for row in stations where row.y>y0 && row.y<y1 {heights.append(row.y);heights.append(row.y+1e-6)}
        return heights.map { bounds(at:$0) }.reduce((-1e9,1e9,1e9)) { (Swift.max($0.0,$1.rear),Swift.min($0.1,$1.front),Swift.min($0.2,$1.half)) }
    }
    public var ceiling: Double { roof.y }
    /// The floor's centroid along the hull.
    public var centroid: Double { (floor.front-floor.rear)/2 }
}

/// Where the engine sits, and how its parts map into vehicle space.
public struct EnginePlacement {
    public let layout: EngineLayout
    /// +1 when the output flange faces forward. The output always faces the drive sprockets.
    public let direction: Double
    /// The crank axis halfway along the block, in vehicle space.
    public let origin: SIMD3<Double>
    public init(_ d: VehicleDesign,layout: EngineLayout? = nil) {
        let l = layout ?? EngineLayout(d.powertrain.engine)
        self.layout = l
        direction = d.runningGear.sprocket == .front ? 1 : -1
        let floor = HullInterior(d).floorHeight
        let middle = (l.front+l.rear)/2
        let e = d.powertrain.engine
        origin = SIMD3(e.position+direction*middle,floor+l.crankHeight,e.lateral)
    }
    /// Engine space to vehicle space. A proper rotation, so faces keep their winding.
    public func vehicle(_ p: SIMD3<Double>) -> SIMD3<Double> {
        origin+SIMD3(-direction*p.y,p.z,-direction*p.x)
    }
    public func vehicle(_ b: EngineBox) -> EngineBox { EngineBox(vehicle(b.min),vehicle(b.max)) }
}

public struct EngineFit: Equatable {
    /// Room between the top of the engine and the roof, in metres. Negative when it pokes through.
    public let roofClearance: Double
    public let fitsFloor: Bool
    public let fouledTurrets: [Int]
}

public extension VehicleDesign {
    var engineLayout: EngineLayout { EngineLayout(powertrain.engine) }
    var enginePlacement: EnginePlacement { EnginePlacement(self) }

    /// Where the engine's centre may go: along the hull and across it. Nil when it doesn't fit at all.
    func engineRange() -> (x: ClosedRange<Double>, z: ClosedRange<Double>)? {
        let layout = engineLayout, interior = HullInterior(self)
        var probe = self
        probe.powertrain.engine.position = 0; probe.powertrain.engine.lateral = 0
        let placed = EnginePlacement(probe,layout:layout)
        var x = (-1e9,1e9), z = (-1e9,1e9)
        for b in layout.boxes {
            let v = placed.vehicle(b), y0 = Swift.max(v.min.y,interior.floorHeight), y1 = Swift.min(v.max.y,interior.ceiling)
            guard y1 > y0 else { continue }
            let room = interior.bounds(from:y0,to:y1)
            x = (Swift.max(x.0,room.rear-v.min.x),Swift.min(x.1,room.front-v.max.x))
            z = (Swift.max(z.0,-room.half-v.min.z),Swift.min(z.1,room.half-v.max.z))
        }
        // The transmission, steering, final drives and driver hold the ends of the hull. The engine keeps clear of them,
        // leaving room in front of the gearbox for the propeller shaft's joints.
        let extents = layout.boxes.map { placed.vehicle($0) }
        let low = extents.map(\.min.x).min() ?? 0, high = extents.map(\.max.x).max() ?? 0
        // The propeller shaft climbs or drops from the crank to the gearbox input; its joints stay under 10°.
        let drive = DrivetrainLayout(self)
        let rise = abs(drive.origin.y-(interior.floorHeight+layout.crankHeight))
        let shaftGap = DrivetrainLayout.engineClearance(forRise:rise)
        for part in drive.parts {
            // The clutch end of the gearbox is the nearest box to the engine, so the shaft's room is kept from it.
            let gap = part.component == .gearbox ? shaftGap : 0.04
            if (part.box.min.x+part.box.max.x)/2 > interior.centroid { x.1 = Swift.min(x.1,part.box.min.x-gap-high) }
            else { x.0 = Swift.max(x.0,part.box.max.x+gap-low) }
        }
        guard x.0 <= x.1, z.0 <= z.1 else { return nil }
        return (x.0...x.1,z.0...z.1)
    }
    /// Moves the engine as near to `proposed` as fits. Within `snap` metres it settles on the floor's centroid and the centreline.
    /// Returns which guides it snapped to.
    @discardableResult
    mutating func moveEngine(to proposed: SIMD2<Double>,snap: Double = 0) -> (centroid: Bool, centreline: Bool) {
        var p = proposed
        let centroid = HullInterior(self).centroid
        let onCentroid = abs(p.x-centroid) < snap, onCentreline = abs(p.y) < snap
        if onCentroid { p.x = centroid }
        if onCentreline { p.y = 0 }
        if let range = engineRange() {
            p.x = min(range.x.upperBound,max(range.x.lowerBound,p.x))
            p.y = min(range.z.upperBound,max(range.z.lowerBound,p.y))
        }
        powertrain.engine.position = p.x; powertrain.engine.lateral = p.y
        return (onCentroid && p.x == centroid,onCentreline && p.y == 0)
    }
    /// Keeps the engine inside the hull after it or the hull changes size.
    mutating func containEngine() {
        moveEngine(to:SIMD2(powertrain.engine.position,powertrain.engine.lateral))
    }
    func engineFit() -> EngineFit {
        let placed = enginePlacement, interior = HullInterior(self)
        var top = -1e9
        for b in placed.layout.boxes { top = Swift.max(top,placed.vehicle(b).max.y) }
        var fouled: [Int] = []
        let deckY = RoofDeck(hull).height+HullInterior.benchLift
        for i in 0..<mountCount {
            let t = self[mount:i], r = t.ring.diameter/2, bottom = deckY-t.basket.depth
            let clash = placed.layout.boxes.contains { b in
                let v = placed.vehicle(b)
                guard v.max.y > bottom else { return false }
                let cx = Swift.min(Swift.max(t.ring.position,v.min.x),v.max.x), cz = Swift.min(Swift.max(t.ring.lateral,v.min.z),v.max.z)
                return hypot(cx-t.ring.position,cz-t.ring.lateral) < r
            }
            if clash { fouled.append(i) }
        }
        return EngineFit(roofClearance:interior.ceiling-hull.roof.thickness/1000-top,fitsFloor:engineRange() != nil,fouledTurrets:fouled)
    }
}
