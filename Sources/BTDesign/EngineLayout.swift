import Foundation
import simd
import BTCore

// The engine assembled from its modular assets. Which assets go in follows the design: its arrangement, cycle, fuel,
// cooling and air supply; a twin installation stands two engines side by side with a gear case joining their outputs.
// Every module keeps its own bounding box, taken from its mesh, so what the hull fits around is what the workshop draws.

public enum EnginePart: Hashable {
    case crankcase, bank(Int), exhaustCollector, frontCase, flywheel, starter, generator, oilFilter, mounts, transferCase
    case injectionPump, carburettor(Int), ignition, airCleaner(Int), blower, turbo(Int), intercooler, scavengeBlower, coolingFan
    case turbineIntake, compressor, combustor, powerTurbine, recuperator, reductionGear, turbineExhaust, accessoryGear

    public var title: String {
        func letter(_ i: Int) -> String { String(UnicodeScalar(UInt8(65+min(i,25)))) }
        switch self {
        case .crankcase: return "Crankcase"
        case .bank(let i): return "Cylinder bank \(letter(i))"
        case .exhaustCollector: return "Exhaust collector"
        case .frontCase: return "Timing case"
        case .flywheel: return "Flywheel housing"
        case .starter: return "Starter"
        case .generator: return "Generator"
        case .oilFilter: return "Oil filter"
        case .mounts: return "Bearers"
        case .transferCase: return "Twin gear case"
        case .injectionPump: return "Injection pump"
        case .carburettor(let i): return "Carburettor \(i+1)"
        case .ignition: return "Magnetos"
        case .airCleaner(let i): return "Air cleaner \(i+1)"
        case .blower: return "Supercharger"
        case .turbo(let i): return "Turbocharger \(i+1)"
        case .intercooler: return "Intercooler"
        case .scavengeBlower: return "Scavenge blower"
        case .coolingFan: return "Cooling fans"
        case .turbineIntake: return "Intake plenum"
        case .compressor: return "Compressor"
        case .combustor: return "Combustor"
        case .powerTurbine: return "Power turbine"
        case .recuperator: return "Recuperator"
        case .reductionGear: return "Reduction gearbox"
        case .turbineExhaust: return "Exhaust stack"
        case .accessoryGear: return "Accessory gearbox"
        }
    }
}

/// One asset in place: its mesh is `vertices` of the layout's mesh, in engine space.
public struct EngineModule {
    public let part: EnginePart
    /// Which of a twin's engines it belongs to; nil for the gear case they share.
    public let unit: Int?
    public let box: EngineBox
    public let vertices: Range<Int>
}

public struct EngineLayout {
    public let engine: Engine
    public let geometry: EngineGeometry
    public let modules: [EngineModule]
    /// Every module, in engine space: x across, y along the crank towards the front, z up from the crank.
    public let mesh: Mesh
    /// Each engine's offset across the installation; one entry unless it is a twin.
    public let unitShifts: [SIMD3<Double>]
    /// Height of the crank (or output shaft) above the hull floor the bearers stand on.
    public let crankHeight: Double
    /// Where the propeller shaft's companion flange bolts on, along the crank.
    public let outputFace: Double
    /// The installation's ends along the crank.
    public let front: Double, rear: Double
    public let envelope: EngineBox

    public var boxes: [EngineBox] { modules.map(\.box) }
    public var kb: Double { geometry.kb }
    public var kc: Double { geometry.kc }

    /// The assets one engine carries.
    public static func parts(_ g: EngineGeometry) -> [EnginePart] {
        let e = g.engine
        if !e.isPiston {
            var p: [EnginePart] = [.turbineIntake,.compressor,.combustor,.powerTurbine,.turbineExhaust,.reductionGear,.accessoryGear]
            if e.recuperator { p.insert(.recuperator,at:4) }
            return p
        }
        var p: [EnginePart] = [.crankcase]
        p += g.banks.indices.map { .bank($0) }
        if e.arrangement == .radial { p.append(.exhaustCollector) }
        p += [.frontCase,.flywheel,.starter,.generator,.oilFilter]
        if g.hasInjectionPump { p.append(.injectionPump) }
        if e.isSpark { p.append(.ignition) }
        if g.hasRoots { p.append(.scavengeBlower) }
        if g.hasBlower { p.append(.blower) }
        p += g.turboBanks.indices.map { .turbo($0) }
        if e.aspiration == .intercooled { p.append(.intercooler) }
        p += (0..<g.airCleanerCount).map { .airCleaner($0) }
        if g.carburetted { p += (0..<g.airCleanerCount).map { .carburettor($0) } }
        if e.isAirCooled { p.append(.coolingFan) }
        return p
    }

    public init(_ e: Engine) {
        let key = e.design
        if let hit = EngineLayoutCache.shared.layout(key) { self = hit; return }
        self.init(building:key)
        EngineLayoutCache.shared.store(self)
    }

    private init(building e: Engine) {
        engine = e
        let g = EngineGeometry(e)
        geometry = g
        var builder = EngineAssetBuilder(g)
        var modules: [EngineModule] = []
        func add(_ part: EnginePart,unit: Int?) {
            let start = builder.mesh.vertices.count
            builder.build(part)
            let range = start..<builder.mesh.vertices.count
            guard !range.isEmpty else { return }
            let points = builder.mesh.vertices[range].map { SIMD3<Double>($0.position) }
            modules.append(EngineModule(part:part,unit:unit,box:EngineBox(points:points),vertices:range))
        }
        let parts = Self.parts(g)

        // A twin stands its engines side by side, each with its starter on the outside, clear of the gear case between.
        var shifts = [SIMD3<Double>(0,0,0)]
        if e.units == 2 {
            var probe = EngineAssetBuilder(g)
            for part in parts { probe.build(part) }
            let xs = probe.mesh.vertices.map { Double($0.position.x) }
            let minX = xs.min() ?? -0.5, maxX = xs.max() ?? 0.5
            shifts = [SIMD3(-(maxX+0.05),0,0),SIMD3(-minX+0.05,0,0)]
        }
        for (u,shift) in shifts.enumerated() {
            builder.shift = shift
            builder.starterSide = shifts.count == 2 ? (u == 0 ? -1 : 1) : 1
            for part in parts { add(part,unit:shifts.count == 2 ? u : nil) }
        }
        builder.shift = SIMD3(0,0,0)
        var outputFace = g.outputFace
        if shifts.count == 2 {
            builder.unitCentres = shifts.map(\.x)
            add(.transferCase,unit:nil)
            outputFace = g.face-0.17*g.kb-0.045*g.kb
        }

        // Bearers down to the floor under the lowest part.
        let lowest = builder.mesh.vertices.map { Double($0.position.z) }.min() ?? -0.4
        builder.floorZ = lowest-0.021
        for (u,shift) in shifts.enumerated() {
            builder.shift = shift
            add(.mounts,unit:shifts.count == 2 ? u : nil)
        }

        self.modules = modules
        mesh = builder.mesh
        unitShifts = shifts
        crankHeight = -builder.floorZ
        self.outputFace = outputFace
        let env = EngineBox(points:modules.flatMap { [$0.box.min,$0.box.max] })
        envelope = env
        front = env.max.y
        rear = min(env.min.y,outputFace)
    }
}

/// The last few layouts built: designs change one value at a time, and dragging the engine about doesn't change its design.
final class EngineLayoutCache {
    static let shared = EngineLayoutCache()
    private let lock = NSLock()
    private var entries: [EngineLayout] = []

    func layout(_ e: Engine) -> EngineLayout? {
        lock.lock(); defer { lock.unlock() }
        guard let i = entries.firstIndex(where: { $0.engine == e }) else { return nil }
        let hit = entries.remove(at:i)
        entries.insert(hit,at:0)
        return hit
    }
    func store(_ layout: EngineLayout) {
        lock.lock(); defer { lock.unlock() }
        entries.removeAll { $0.engine == layout.engine }
        entries.insert(layout,at:0)
        if entries.count > 6 { entries.removeLast(entries.count-6) }
    }
}
