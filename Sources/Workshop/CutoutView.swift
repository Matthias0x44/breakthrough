import Cocoa
import simd
import BTCore
import BTDesign
import BTShell

/// Projection and roof-plane picking share the exact camera, viewport and panel lens shift used by Metal.
struct DeckProjection {
    let eye:V3
    let vp: M4
    let size: CGSize
    let flipped: Bool
    init(camera:Camera,size:CGSize,flipped:Bool) {
        eye=camera.eye; self.size=size; self.flipped=flipped
        vp=camera.viewProjection(aspect:Float(max(1,size.width)/max(1,size.height)))
    }
    func screen(_ p:V3) -> CGPoint? {
        let q=vp*V4(p,1)
        guard q.w>0.01, q.z>=0, q.z<=q.w else { return nil }
        let y=CGFloat(q.y/q.w)*(flipped ? -1:1)
        return CGPoint(x:(CGFloat(q.x/q.w)+1)*size.width/2,y:(y+1)*size.height/2)
    }
    func ray(_ point:CGPoint) -> (V3,V3)? {
        guard size.width>0,size.height>0 else { return nil }
        let x=Float(2*point.x/size.width-1), y=Float(2*point.y/size.height-1)*(flipped ? -1:1)
        let inv=vp.inverse, a=inv*V4(x,y,0,1), b=inv*V4(x,y,0.95,1)
        let from=V3(a.x,a.y,a.z)/a.w,to=V3(b.x,b.y,b.z)/b.w
        return (from,simd_normalize(to-from))
    }
    func onPlane(_ point:CGPoint,height:Float) -> SIMD2<Double>? {
        guard let (from,direction)=ray(point) else {return nil}
        guard abs(direction.y)>1e-6 else { return nil }
        let t=(height-from.y)/direction.y
        guard t>=0 else { return nil }
        let hit=from+t*direction
        return SIMD2(Double(hit.x),Double(hit.z))
    }
}

private struct RingMark {
    var center:CGPoint
    var points:[CGPoint]
    var selected:Bool
    var cube:Bool
}
/// How a face or edge outline is drawn: picked, copied there by mirroring, or under the pointer.
private enum OutlineStyle {case selected, mirrored, hovered}
private final class CutoutOverlay:NSView {
    var marks=[RingMark]()
    var outlines=[(points:[CGPoint],style:OutlineStyle,masks:[[CGPoint]])]()

    override var isFlipped:Bool {superview?.isFlipped ?? false}
    override func hitTest(_ point:NSPoint)->NSView? {nil}
    override func draw(_ dirtyRect:NSRect) {
        let accent=NSColor(calibratedRed:0.96,green:0.73,blue:0.34,alpha:1)
        for outline in outlines where outline.points.count>=2 {
            NSGraphicsContext.saveGraphicsState()
            for mask in outline.masks where mask.count>=3 {
                let clip=NSBezierPath(rect:bounds.insetBy(dx:-8,dy:-8)); clip.windingRule = .evenOdd
                clip.move(to:mask[0]);mask.dropFirst().forEach {clip.line(to:$0)};clip.close();clip.addClip()
            }
            let points=outline.points, path=NSBezierPath()
            path.move(to:points[0]); points.dropFirst().forEach {path.line(to:$0)}
            let color=outline.style == .hovered ? NSColor.white:accent
            let fill:CGFloat=outline.style == .mirrored ? 0.06:0.11, stroke:CGFloat=[.selected:0.96,.mirrored:0.62,.hovered:0.72][outline.style]!
            if points.count>2 {path.close();color.withAlphaComponent(fill).setFill();path.fill()}
            color.withAlphaComponent(stroke).setStroke()
            if outline.style == .mirrored {path.setLineDash([5,3],count:2,phase:0)}
            path.lineWidth=points.count==2 ? (outline.style == .mirrored ? 2:3):1.5;path.stroke()
            if points.count==2 {
                color.setFill()
                for p in points {NSBezierPath(ovalIn:NSRect(x:p.x-3,y:p.y-3,width:6,height:6)).fill()}
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        for mark in marks {
            if let first=mark.points.first {
                let ring=NSBezierPath();ring.move(to:first)
                for p in mark.points.dropFirst(){ring.line(to:p)}
                ring.close();ring.lineWidth=mark.selected ? 1.6:1
                accent.withAlphaComponent(mark.selected ? 0.88:0.47).setStroke();ring.stroke()
            }
            if mark.cube {
                let c=mark.center,sign:CGFloat=isFlipped ? -1:1
                func point(_ x:CGFloat,_ y:CGFloat)->CGPoint { CGPoint(x:c.x+x,y:c.y+y*sign) }
                let t=point(0,9),l=point(-8,5),r=point(8,5),m=point(0,1),bottom=point(0,-9)
                for (vertices,brightness) in [([t,r,m,l],1.0),([l,m,bottom,point(-8,-5)],0.79),([m,r,point(8,-5),bottom],0.58)] {
                    let path=NSBezierPath();path.move(to:vertices[0]);vertices.dropFirst().forEach { path.line(to:$0) };path.close()
                    NSColor(calibratedRed:brightness,green:brightness*0.82,blue:brightness*0.52,alpha:1).setFill();path.fill()
                    NSColor.black.withAlphaComponent(0.72).setStroke();path.lineWidth=0.8;path.stroke()
                }
            }
        }
    }
}

final class CutoutView: InputView {
    weak var store:WorkshopStore?
    private let overlay=CutoutOverlay()
    private var projection:DeckProjection?
    private var tracking:NSTrackingArea?
    private var hover:CGPoint?
    /// `none` is a press outside every ring: it moves nothing and deselects the cutout if it ends as a click.
    private enum Drag {case resize(Double,Double), move(SIMD2<Double>,SIMD2<Double>), none}
    private struct Gesture {let mount:Int;let start:CGPoint;let drag:Drag;let deselectOnClick:Bool;var moved=false}
    private var gesture:Gesture?
    private var formDrag:FormDrag?
    private var picking:FormPicking?
    private var surfaceDesign:VehicleDesign?
    private var surfaceCutaway=CutawayScope.closed
    private var surfaces=[FormFace]()
    private var lastPointer:CGPoint?
    private var lastFormKeys=[FormKey]()
    private var lastMirror=MirrorAxes.sides
    private var lastTool:FormTool?
    private var lastDragging=false
    private let engineTool=EngineTool()
    private let shaftTool=ShaftRouteTool()

    func install(_ store:WorkshopStore) {
        self.store=store
        overlay.frame=bounds; overlay.autoresizingMask=[.width,.height];addSubview(overlay)
        engineTool.install(in:self)
        shaftTool.install(in:self)
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old=tracking {removeTrackingArea(old)}
        let t=NSTrackingArea(rect:.zero,options:[.mouseMoved,.mouseEnteredAndExited,.activeInKeyWindow,.inVisibleRect],owner:self,userInfo:nil)
        addTrackingArea(t);tracking=t
    }
    private func ringHeight(_ d:VehicleDesign,_ i:Int)->Float {
        BenchVehicle.deckY(d)+(store?.cutawayScope == .turret(i) ? 0:Float(d[mount:i].shell?.height ?? 0))+0.025
    }
    private func center(_ d:VehicleDesign,_ i:Int)->V3 {
        let r=d[mount:i].ring
        return V3(Float(r.position),ringHeight(d,i),Float(r.lateral))
    }
    private func nearest(_ p:CGPoint,_ d:VehicleDesign,within radius:CGFloat)->Int? {
        var result:Int?,best=radius
        for i in 0..<d.mountCount {
            guard let q=projection?.screen(center(d,i)) else {continue}
            let dist=hypot(p.x-q.x,p.y-q.y)
            if dist<best {best=dist;result=i}
        }
        return result
    }
    /// The ring whose opening the point is inside.
    private func under(_ p:CGPoint,_ d:VehicleDesign)->Int? {
        for i in 0..<d.mountCount {
            guard let hit=projection?.onPlane(p,height:ringHeight(d,i)) else { continue }
            let r=d[mount:i].ring,delta=hit-r.center
            if hypot(delta.x,delta.y)<=r.diameter/2 {return i}
        }
        return nil
    }
    /// The cube at a ring's centre is the resize handle.
    private static let cubeReach:CGFloat=11
    private func updateCursor() {
        guard let store,let p=hover,store.formTool == .inspect,!store.cutaway else {NSCursor.arrow.set();return}
        if case .move? = gesture?.drag, gesture?.moved == true {NSCursor.closedHand.set();return}
        let d=store.design
        if gesture != nil || nearest(p,d,within:Self.cubeReach) != nil {
            if case .none? = gesture?.drag {NSCursor.arrow.set()} else if case .move? = gesture?.drag {NSCursor.openHand.set()} else {NSCursor.resizeLeftRight.set()}
        } else if under(p,d) != nil {NSCursor.openHand.set()} else {NSCursor.arrow.set()}
    }
    func update(camera:Camera) {
        let previous=projection
        projection=DeckProjection(camera:camera,size:bounds.size,flipped:isFlipped)
        guard let store, let projection else {return}
        engineTool.update(store:store,projection:projection,hover:hover)
        shaftTool.update(store,projection)
        let d=store.design
        if store.formTool != .inspect {
            let changed=surfaceDesign != d || surfaceCutaway != store.cutawayScope
            if !changed, let previous, simd_equal(previous.vp,projection.vp), previous.size==bounds.size,
               lastPointer==hover, lastFormKeys==store.formKeys, lastMirror==store.mirror, lastTool==store.formTool, lastDragging==(formDrag != nil) {return}
            lastPointer=hover;lastFormKeys=store.formKeys;lastMirror=store.mirror;lastTool=store.formTool;lastDragging=formDrag != nil
            if changed {
                surfaces=FormGeometry.faces(d,scope:store.cutawayScope)
                surfaceDesign=d;surfaceCutaway=store.cutawayScope
            }
            let picker=FormPicking(faces:surfaces,design:d,projection:projection)
            picking=picker;overlay.marks=[]
            let selected=store.formKeys.compactMap {picker.lookup($0)}
            let copies=FormGeometry.mirrored(selected,among:surfaces,in:d,mirror:store.mirror).dropFirst(selected.count)
            let hovered=formDrag==nil ? hover.flatMap { picker.pick($0,tool:store.formTool) }:nil
            overlay.outlines=[]
            var drawn=[(FormFace,OutlineStyle)]()
            drawn+=copies.map {($0,.mirrored)}
            drawn+=selected.map {($0,.selected)}
            if let hovered,!selected.contains(where:{$0.key==hovered.key}) {drawn.append((hovered,.hovered))}
            for (face,style) in drawn {
                let points=face.outline.compactMap {projection.screen($0)}
                if points.count==face.outline.count {overlay.outlines.append((points,style,picker.masks(for:face)))}
            }
            overlay.needsDisplay=true
            return
        }
        picking=nil;lastTool=nil
        if !overlay.outlines.isEmpty {overlay.outlines=[];overlay.needsDisplay=true}
        if store.cutaway {overlay.marks=[];overlay.needsDisplay=true;return}
        // The cube shows while the pointer is over the opening or near its centre, and while the ring is being edited.
        let hovered=hover.flatMap{nearest($0,d,within:32) ?? under($0,d)}
        var marks=[RingMark]()

        for i in 0..<d.mountCount {
            let editing:Bool={ if case .none? = gesture?.drag {return false}; return gesture?.mount==i }()
            let selected=store.cutoutSelected && store.mountIndex==i, cube=hovered==i || editing
            guard (selected || cube),let origin=projection.screen(center(d,i)) else {continue}
            let c=center(d,i),r=Float(d[mount:i].ring.diameter/2)
            let points=(0..<48).compactMap {j -> CGPoint? in
                let a=Float(j)*2 * .pi/48
                return projection.screen(c+V3(cos(a)*r,0,sin(a)*r))
            }
            marks.append(RingMark(center:origin,points:points,selected:selected,cube:cube))
        }
        if !marks.isEmpty || !overlay.marks.isEmpty {overlay.marks=marks;overlay.needsDisplay=true}
    }
    override func mouseMoved(with event:NSEvent) {hover=convert(event.locationInWindow,from:nil);updateCursor()}
    override func mouseEntered(with event:NSEvent){mouseMoved(with:event)}
    override func mouseExited(with event:NSEvent){hover=nil;updateCursor()}
    override func mouseDown(with event:NSEvent) {
        super.mouseDown(with:event);gesture=nil;formDrag=nil
        let modifiers=event.modifierFlags.intersection([.shift,.option,.command,.control])
        guard let store,let projection else {return}
        let p=convert(event.locationInWindow,from:nil),d=store.design
        // Shift or Command adds a face or edge to the selection, or takes it away.
        if store.formTool != .inspect {
            guard modifiers.subtracting([.shift,.command]).isEmpty else {return}
            hover=p
            formDrag=picking.flatMap {FormDrag.begin(at:p,picker:$0,store:store,adding:!modifiers.isEmpty)}
            return
        }
        guard modifiers.isEmpty else {return}
        hover=p
        if store.routeLink != nil {shaftTool.begin(p,store:store,projection:projection);return}
        if engineTool.mouseDown(at:p,store:store,projection:projection) {return}
        // A click on nothing in the cutaway lets go of the part, and the camera recentres.
        guard !store.cutaway else {
            if store.partSelected || store.cutoutSelected {gesture=Gesture(mount:store.mountIndex,start:p,drag:.none,deselectOnClick:true)}
            return
        }
        // Dragging the cube resizes the ring and dragging inside the opening moves it. A press anywhere else moves nothing;
        // as a plain click it deselects the cutout.
        let i:Int, drag:Drag
        if let cube=nearest(p,d,within:Self.cubeReach) {
            let c=center(d,cube)
            guard let origin=projection.screen(c) else {return}
            let px=[V3(1,0,0),V3(0,0,1)].compactMap{projection.screen(c+$0)}.map{hypot($0.x-origin.x,$0.y-origin.y)}.max() ?? 45
            i=cube; drag = .resize(d[mount:cube].ring.diameter,2/Double(max(1,px)))
        } else if let ring=under(p,d), let hit=projection.onPlane(p,height:ringHeight(d,ring)) {
            i=ring; drag = .move(d[mount:ring].ring.center,hit)
        } else {
            if store.cutoutSelected || store.partSelected {gesture=Gesture(mount:store.mountIndex,start:p,drag:.none,deselectOnClick:true)}
            return
        }
        store.selectMount(i)
        gesture=Gesture(mount:i,start:p,drag:drag,deselectOnClick:false)
        updateCursor()
    }
    override func mouseDragged(with event:NSEvent) {
        if let store,store.routeLink != nil,let projection {
            shaftTool.move(convert(event.locationInWindow,from:nil),store:store,projection:projection);return
        }
        if let drag=formDrag,let store {
            drag.apply(at:convert(event.locationInWindow,from:nil),to:store)
            return
        }
        if let store,let projection,
           engineTool.mouseDragged(at:convert(event.locationInWindow,from:nil),free:event.modifierFlags.contains(.command),store:store,projection:projection) {return}
        // A left drag only edits; the camera moves with the right button.
        guard var g=gesture, let store,let projection else {return}
        let p=convert(event.locationInWindow,from:nil)
        let dx=p.x-g.start.x,dy=(p.y-g.start.y)*(isFlipped ? -1:1)
        if !g.moved && hypot(dx,dy)<3 {return}
        if case .none = g.drag {g.moved=true;gesture=g;return}
        g.moved=true;gesture=g;hover=p;updateCursor()
        guard g.mount<store.design.mountCount else {gesture=nil;return}
        var d=store.design
        switch g.drag {
        case let .resize(original,scale):
            let delta=abs(dx)>=abs(dy) ? dx:dy
            d.resizeMount(g.mount,to:original+Double(delta)*scale)
        case let .move(original,start):
            guard let hit=projection.onPlane(p,height:ringHeight(d,g.mount)) else {return}
            d.moveMount(g.mount,to:original+(hit-start),snap:0.09)
        case .none:
            return
        }
        if d != store.design {store.design=d}
    }
    /// Escape lets go of the selected faces or edges, closes the shaft route editor, then lets go of the selected part or cutout.
    override func keyDown(with event:NSEvent) {
        if event.keyCode==53,event.modifierFlags.intersection([.shift,.option,.command,.control]).isEmpty,let store {
            if store.formTool != .inspect && store.formSelection != nil {store.formSelection=nil;return}
            if store.routeLink != nil {store.routeLink=nil;return}
            if store.partSelected || store.cutoutSelected {store.deselect();return}
        }
        super.keyDown(with:event)
    }
    // Camera: right-drag orbits round the bay and Shift-right-drag pans.
    override func rightMouseDown(with event:NSEvent) {window?.makeFirstResponder(self)}
    override func rightMouseDragged(with event:NSEvent) {
        let delta=SIMD2(Float(event.deltaX),Float(event.deltaY))
        if event.modifierFlags.contains(.shift) {pointer.pan+=delta} else {pointer.orbit+=delta}
    }
    override func mouseUp(with event:NSEvent) {
        if let drag=formDrag,let store {drag.end(on:store);store.recordFormEdit(from:drag.original,undo:undoManager)}
        formDrag=nil
        if let store {shaftTool.end(store,undo:undoManager)}
        if let store {_=engineTool.mouseUp(store:store,undo:undoManager,projection:projection)}
        if let g=gesture,!g.moved,g.deselectOnClick {store?.deselect()}
        gesture=nil;super.mouseUp(with:event);updateCursor()
    }
}
