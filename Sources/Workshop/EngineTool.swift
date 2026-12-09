import Cocoa
import simd
import BTCore
import BTDesign

/// Picks the power train in the hull cutaway, drags the V12 and runs shafts. The engine slides on the floor plate; within
/// 10 cm its centre settles on the floor's centroid along the hull and on the centreline across it, without marking either.
/// Hold ⌘ to place it freely. Clicking the gearbox (clutch included), steering (or the driver's place) or a final drive
/// selects that part; they follow the hull and the sprockets, so they do not drag. Only fitted parts can be picked.
/// While the engine area is open, every flange without a shaft shows as a ring: dragging from one to its partner on
/// another fitted part runs a shaft between them.
final class EngineTool {
    static let snap = 0.10
    private let overlay = EngineOverlay()
    private struct Drag {
        let start: CGPoint, grab: SIMD2<Double>, original: SIMD2<Double>, height: Float
        var moved = false
    }
    private var drag: Drag?
    /// A shaft being pulled from a free flange, and where the pointer is.
    private struct Connect { let port: Port; var pointer: CGPoint }
    private var connect: Connect?
    static let portReach: CGFloat = 10, snapReach: CGFloat = 16
    private var geometryDesign: VehicleDesign?
    private var geometry = Geometry()

    /// Every pickable box with its part, in vehicle space, the floor height the outlines are drawn at, and the free flanges.
    private struct Geometry {
        var boxes: [(component: Component, lo: V3, hi: V3)] = []
        var floor: Float = 0
        var ports: [Port] = []
    }
    /// A flange on a fitted part with no shaft on it yet, and the flange its shaft would run to.
    private struct Port {
        let link: ShaftLink, at: V3, partner: V3, partnerFitted: Bool
    }
    static let train = Component.train

    func install(in view: NSView) {
        overlay.frame = view.bounds; overlay.autoresizingMask = [.width,.height]; view.addSubview(overlay)
    }

    private func enabled(_ store: WorkshopStore) -> Bool { store.cutaway && store.formTool == .inspect && store.routeLink == nil }

    private func refresh(_ d: VehicleDesign) {
        guard geometryDesign != d else { return }
        geometryDesign = d
        let placed = d.enginePlacement
        func v(_ p: SIMD3<Double>) -> V3 { V3(Float(p.x),Float(p.y),Float(p.z)) }
        var g = Geometry()
        if d.powertrain.isFitted(.engine) { g.boxes = placed.layout.boxes.map { placed.vehicle($0) }.map { (.engine,v($0.min),v($0.max)) } }
        g.boxes += d.drivetrainLayout.parts.map { ($0.component,v($0.box.min),v($0.box.max)) }
        g.floor = Float(HullInterior(d).floorHeight)+0.004
        let layout = d.drivetrainLayout, train = d.powertrain
        for link in ShaftLink.allCases where !layout.connected.contains(link) {
            let run = layout.shaft(link)
            for (part,at,other,partner) in [(link.from,run.start,link.to,run.end),(link.to,run.end,link.from,run.start)] where train.isFitted(part) {
                g.ports.append(Port(link:link,at:v(at),partner:v(partner),partnerFitted:train.isFitted(other)))
            }
        }
        geometry = g
    }

    /// Floor outlines of a part: one round the whole engine, one round each box of the others.
    private func footprints(_ component: Component) -> [[V3]] {
        let boxes = geometry.boxes.filter { $0.component == component }
        guard !boxes.isEmpty else { return [] }
        let y = geometry.floor
        func outline(_ lo: V3,_ hi: V3) -> [V3] { [V3(lo.x,y,lo.z),V3(hi.x,y,lo.z),V3(hi.x,y,hi.z),V3(lo.x,y,hi.z)] }
        if component == .engine {
            let lo = boxes.map(\.lo).reduce(V3(repeating:.infinity)) { simd_min($0,$1) }
            let hi = boxes.map(\.hi).reduce(V3(repeating:-.infinity)) { simd_max($0,$1) }
            return [outline(lo,hi)]
        }
        return boxes.map { outline($0.lo,$0.hi) }
    }

    /// The part a pointer ray meets first, and where.
    private func hit(_ p: CGPoint,_ store: WorkshopStore,_ projection: DeckProjection) -> (component: Component, point: V3)? {
        guard let (from,direction) = projection.ray(p) else { return nil }
        refresh(store.design)
        var best = Float.infinity, part = Component.engine
        for (component,lo,hi) in geometry.boxes {
            var near: Float = 0, far = Float.infinity
            var inside = true
            for a in 0..<3 {
                if abs(direction[a]) < 1e-7 {
                    if from[a] < lo[a] || from[a] > hi[a] { inside = false; break }
                    continue
                }
                var t0 = (lo[a]-from[a])/direction[a], t1 = (hi[a]-from[a])/direction[a]
                if t0 > t1 { swap(&t0,&t1) }
                near = max(near,t0); far = min(far,t1)
                if near > far { inside = false; break }
            }
            if inside && near < best { best = near; part = component }
        }
        return best.isFinite ? (part,from+best*direction) : nil
    }

    // MARK: Pointer

    private func showsPorts(_ store: WorkshopStore) -> Bool { enabled(store) && store.area == .powertrain }
    /// The free flange nearest the pointer on screen, within reach.
    private func port(near p: CGPoint,_ projection: DeckProjection) -> Port? {
        geometry.ports.compactMap { port -> (Port,CGFloat)? in
            guard let q = projection.screen(port.at) else { return nil }
            return (port,hypot(q.x-p.x,q.y-p.y))
        }.filter { $0.1 <= Self.portReach }.min { $0.1 < $1.1 }?.0
    }

    /// Starts a shaft from a free flange, or selects the part under the click and starts a drag when it is the engine.
    /// Returns false to let the view handle the click.
    func mouseDown(at p: CGPoint,store: WorkshopStore,projection: DeckProjection) -> Bool {
        guard enabled(store) else { return false }
        refresh(store.design)
        if showsPorts(store), let port = port(near:p,projection) {
            connect = Connect(port:port,pointer:p)
            return true
        }
        guard let (component,point) = hit(p,store,projection) else { return false }
        store.selectTrain(component)
        guard component == .engine else { return true }
        let e = store.design.powertrain.engine
        drag = Drag(start:p,grab:SIMD2(Double(point.x),Double(point.z)),original:SIMD2(e.position,e.lateral),height:point.y)
        return true
    }
    func mouseDragged(at p: CGPoint,free: Bool,store: WorkshopStore,projection: DeckProjection) -> Bool {
        if var c = connect { c.pointer = p; connect = c; return true }
        guard var g = drag else { return false }
        if !g.moved && hypot(p.x-g.start.x,p.y-g.start.y) < 3 { return true }
        g.moved = true; drag = g
        guard let point = projection.onPlane(p,height:g.height) else { return true }
        store.moveEngine(to:g.original+(point-g.grab),snap:free ? 0 : Self.snap)
        return true
    }
    /// Runs the shaft when it is let go over its partner flange. A flange whose partner is not fitted says what is missing.
    func mouseUp(store: WorkshopStore,undo: UndoManager?,projection: DeckProjection?) -> Bool {
        if let c = connect {
            connect = nil
            if !c.port.partnerFitted { store.connect(c.port.link,undo:undo); return true }
            if let projection, let q = projection.screen(c.port.partner), hypot(q.x-c.pointer.x,q.y-c.pointer.y) <= Self.snapReach {
                store.connect(c.port.link,undo:undo)
            }
            return true
        }
        guard let g = drag else { return false }
        drag = nil
        let e = store.design.powertrain.engine, now = SIMD2(e.position,e.lateral)
        if g.moved, now != g.original, let undo { registerMove(store,to:g.original,redo:now,undo:undo) }
        return true
    }
    private func registerMove(_ store: WorkshopStore,to older: SIMD2<Double>,redo newer: SIMD2<Double>,undo: UndoManager) {
        undo.registerUndo(withTarget:store) { [weak self, weak undo] store in
            store.moveEngine(to:older,snap:0)
            if let self, let undo { self.registerMove(store,to:newer,redo:older,undo:undo) }
        }
        undo.setActionName("Move engine")
    }

    // MARK: Overlay

    func update(store: WorkshopStore,projection: DeckProjection,hover: CGPoint?) {
        guard enabled(store) else { connect = nil; clear(); return }
        let selected = store.focusedPart
        refresh(store.design)
        let overPort = connect == nil && showsPorts(store) ? hover.flatMap { port(near:$0,projection) } : nil
        let hovered = drag == nil && connect == nil && overPort == nil ? hover.flatMap { hit($0,store,projection)?.component } : nil
        func screen(_ c: Component?) -> [[CGPoint]] {
            guard let c else { return [] }
            return footprints(c).map { $0.compactMap { projection.screen($0) } }.filter { $0.count == 4 }
        }
        var state = EngineOverlay.State()
        state.selected = screen(selected)
        if hovered != selected { state.hovered = screen(hovered) }
        state.dragging = drag?.moved == true
        if showsPorts(store) {
            state.ports = geometry.ports.compactMap { projection.screen($0.at) }
            state.hot = overPort.flatMap { projection.screen($0.at) }
            if let c = connect, let from = projection.screen(c.port.at) {
                state.lineFrom = from; state.lineTo = c.pointer; state.hot = from
                if c.port.partnerFitted, let q = projection.screen(c.port.partner) {
                    state.target = q
                    if hypot(q.x-c.pointer.x,q.y-c.pointer.y) <= Self.snapReach { state.lineTo = q }
                }
            }
        }
        if state != overlay.state { overlay.state = state; overlay.needsDisplay = true }
    }
    private func clear() {
        if overlay.state != EngineOverlay.State() { overlay.state = EngineOverlay.State(); overlay.needsDisplay = true }
    }
}

/// Draws floor outlines under the selected part in the accent colour and under a hovered one in white, the free flanges as
/// rings, and a shaft being pulled from one to its partner.
private final class EngineOverlay: NSView {
    struct State: Equatable {
        var selected: [[CGPoint]] = [], hovered: [[CGPoint]] = []
        var dragging = false
        var ports: [CGPoint] = [], hot: CGPoint?, target: CGPoint?, lineFrom: CGPoint?, lineTo: CGPoint?
    }
    var state = State()

    override var isFlipped: Bool { superview?.isFlipped ?? false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        let accent = NSColor(calibratedRed:0.96,green:0.73,blue:0.34,alpha:1)
        for (outlines,active) in [(state.hovered,false),(state.selected,true)] {
            let colour = active ? accent : NSColor.white
            for outline in outlines {
                let path = NSBezierPath(); path.move(to:outline[0]); outline.dropFirst().forEach { path.line(to:$0) }; path.close()
                colour.withAlphaComponent(active && state.dragging ? 0.16 : 0.09).setFill(); path.fill()
                colour.withAlphaComponent(active ? 0.9 : 0.6).setStroke(); path.lineWidth = 1.4; path.stroke()
            }
        }
        if let a = state.lineFrom, let b = state.lineTo {
            let line = NSBezierPath(); line.move(to:a); line.line(to:b)
            NSColor.black.withAlphaComponent(0.65).setStroke(); line.lineWidth = 4; line.stroke()
            accent.setStroke(); line.lineWidth = 2; line.setLineDash([6,4],count:2,phase:0); line.stroke()
        }
        func ring(_ p: CGPoint,_ r: CGFloat,fill: NSColor,width: CGFloat) {
            let mark = NSBezierPath(ovalIn:NSRect(x:p.x-r,y:p.y-r,width:r*2,height:r*2))
            fill.setFill(); mark.fill()
            accent.setStroke(); mark.lineWidth = width; mark.stroke()
        }
        for p in state.ports where p != state.hot { ring(p,4.5,fill:NSColor.black.withAlphaComponent(0.7),width:1.5) }
        if let t = state.target { ring(t,7,fill:accent.withAlphaComponent(0.35),width:2) }
        if let h = state.hot { ring(h,6,fill:accent,width:1.5) }
    }
}
