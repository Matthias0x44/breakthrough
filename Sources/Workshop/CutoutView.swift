import Cocoa
import simd
import BTCore
import BTDesign
import BTShell

/// Projection and roof-plane picking share the exact camera, viewport and panel lens shift used by Metal.
struct DeckProjection {
    let vp: M4
    let size: CGSize
    let flipped: Bool
    init(camera:Camera,size:CGSize,flipped:Bool) {
        self.size=size; self.flipped=flipped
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
private final class CutoutOverlay:NSView {
    var marks=[RingMark]()
    var outlines=[(points:[CGPoint],selected:Bool)]()

    override var isFlipped:Bool {superview?.isFlipped ?? false}
    override func hitTest(_ point:NSPoint)->NSView? {nil}
    override func draw(_ dirtyRect:NSRect) {
        let accent=NSColor(calibratedRed:0.96,green:0.73,blue:0.34,alpha:1)
        for outline in outlines where outline.points.count>=2 {
            let points=outline.points, path=NSBezierPath()
            path.move(to:points[0]); points.dropFirst().forEach {path.line(to:$0)}
            let color=outline.selected ? accent:NSColor.white
            if points.count>2 {path.close();color.withAlphaComponent(0.11).setFill();path.fill()}
            color.withAlphaComponent(outline.selected ? 0.96:0.72).setStroke()
            path.lineWidth=points.count==2 ? 3:1.5;path.stroke()
            if points.count==2 {
                color.setFill()
                for p in points {NSBezierPath(ovalIn:NSRect(x:p.x-3,y:p.y-3,width:6,height:6)).fill()}
            }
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
    private enum Drag {case resize(Double,Double), move(SIMD2<Double>,SIMD2<Double>)}
    private struct Gesture {let mount:Int;let start:CGPoint;let drag:Drag;let deselectOnClick:Bool;var moved=false}
    private var gesture:Gesture?
    private var formDrag:FormDrag?
    private var picking:FormPicking?
    private var surfaceDesign:VehicleDesign?
    private var surfaceCutaway=false
    private var surfaces=[FormFace]()

    func install(_ store:WorkshopStore) {
        self.store=store
        overlay.frame=bounds; overlay.autoresizingMask=[.width,.height];addSubview(overlay)
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old=tracking {removeTrackingArea(old)}
        let t=NSTrackingArea(rect:.zero,options:[.mouseMoved,.mouseEnteredAndExited,.activeInKeyWindow,.inVisibleRect],owner:self,userInfo:nil)
        addTrackingArea(t);tracking=t
    }
    private func ringHeight(_ d:VehicleDesign,_ i:Int)->Float {
        BenchVehicle.deckY(d)+Float(d[mount:i].shell?.height ?? 0)+0.025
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
    private func under(_ p:CGPoint,_ d:VehicleDesign)->Int? {
        for i in 0..<d.mountCount {
            guard let hit=projection?.onPlane(p,height:ringHeight(d,i)) else { continue }
            let r=d[mount:i].ring,delta=hit-r.center
            if hypot(delta.x,delta.y)<=r.diameter/2+0.05 {return i}
        }
        return nil
    }
    func update(camera:Camera) {
        projection=DeckProjection(camera:camera,size:bounds.size,flipped:isFlipped)
        guard let store, let projection else {return}
        let d=store.design
        if store.formTool != .inspect {
            if surfaceDesign != d || surfaceCutaway != store.cutaway {
                surfaces=FormGeometry.faces(d,cutaway:store.cutaway)
                surfaceDesign=d;surfaceCutaway=store.cutaway
            }
            let picker=FormPicking(faces:surfaces,design:d,projection:projection)
            picking=picker;overlay.marks=[]
            let selected=picker.lookup(store.formSelection)
            let hovered=formDrag==nil ? hover.flatMap { picker.pick($0,tool:store.formTool) }:nil
            overlay.outlines=[]
            for (face,active) in [(selected,true),(hovered,false)] {
                guard let face, active || face.key != selected?.key else {continue}
                let points=face.outline.compactMap {projection.screen($0)}
                if points.count==face.outline.count {overlay.outlines.append((points,active))}
            }
            overlay.needsDisplay=true
            return
        }
        picking=nil
        if !overlay.outlines.isEmpty {overlay.outlines=[];overlay.needsDisplay=true}
        if store.cutaway {overlay.marks=[];overlay.needsDisplay=true;return}
        let hovered=hover.flatMap{nearest($0,d,within:32)}
        var marks=[RingMark]()
    var outlines=[(points:[CGPoint],selected:Bool)]()

        for i in 0..<d.mountCount {
            let selected=store.cutoutSelected && store.mountIndex==i, cube=hovered==i || gesture?.mount==i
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
    override func mouseMoved(with event:NSEvent) {hover=convert(event.locationInWindow,from:nil)}
    override func mouseEntered(with event:NSEvent){mouseMoved(with:event)}
    override func mouseExited(with event:NSEvent){hover=nil}
    override func mouseDown(with event:NSEvent) {
        super.mouseDown(with:event);gesture=nil;formDrag=nil
        guard event.modifierFlags.intersection([.shift,.option,.command,.control]).isEmpty,
              let store,let projection else {return}
        let p=convert(event.locationInWindow,from:nil),d=store.design
        hover=p
        if store.formTool != .inspect {
            if let pick=picking?.pick(p,tool:store.formTool) {
                store.selectForm(pick)
                formDrag=FormDrag(face:pick,design:d,start:p,projection:projection)
            } else {store.formSelection=nil}
            return
        }
        guard !store.cutaway else {return}
        let cube=nearest(p,d,within:10), ring=under(p,d)
        guard let i=cube ?? ring ?? (store.cutoutSelected ? store.mountIndex:nil) else {return}
        let drag:Drag
        if cube != nil {
            let c=center(d,i), origin=projection.screen(c)!
            let px=[V3(1,0,0),V3(0,0,1)].compactMap{projection.screen(c+$0)}.map{hypot($0.x-origin.x,$0.y-origin.y)}.max() ?? 45
            drag = .resize(d[mount:i].ring.diameter,2/Double(max(1,px)))
        } else {
            guard let hit=projection.onPlane(p,height:ringHeight(d,i)) else {return}
            drag = .move(d[mount:i].ring.center,hit)
        }
        store.selectMount(i)
        gesture=Gesture(mount:i,start:p,drag:drag,deselectOnClick:cube==nil && ring==nil)
    }
    override func mouseDragged(with event:NSEvent) {
        if let drag=formDrag,let store {
            guard store.formSelection==drag.face.key else {formDrag=nil;return}
            let p=convert(event.locationInWindow,from:nil)
            let delta=drag.value(at:p,snap:store.snapForm)
            if hypot(p.x-drag.start.x,p.y-drag.start.y)>=2 || store.design != drag.original {
                let updated=FormGeometry.edited(drag.original,face:drag.face,by:delta)
                if updated != store.design {store.design=updated}
            }
            return
        }
        guard var g=gesture, let store,let projection else {super.mouseDragged(with:event);return}
        let p=convert(event.locationInWindow,from:nil)
        let dx=p.x-g.start.x,dy=(p.y-g.start.y)*(isFlipped ? -1:1)
        if !g.moved && hypot(dx,dy)<3 {return}
        g.moved=true;gesture=g;hover=p
        guard g.mount<store.design.mountCount else {gesture=nil;return}
        var d=store.design
        switch g.drag {
        case let .resize(original,scale):
            let delta=abs(dx)>=abs(dy) ? dx:dy
            d.resizeMount(g.mount,to:original+Double(delta)*scale)
        case let .move(original,start):
            guard let hit=projection.onPlane(p,height:ringHeight(d,g.mount)) else {return}
            d.moveMount(g.mount,to:original+(hit-start),snap:0.09)
        }
        if d != store.design {store.design=d}
    }
    override func mouseUp(with event:NSEvent) {
        if let drag=formDrag,let store {store.recordFormEdit(from:drag.original,undo:undoManager)}
        formDrag=nil
        if let g=gesture,!g.moved,g.deselectOnClick {store?.clearMountSelection()}
        gesture=nil;super.mouseUp(with:event)
    }
}
