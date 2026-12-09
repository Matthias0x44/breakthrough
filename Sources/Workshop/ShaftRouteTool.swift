import Cocoa
import BTCore
import BTDesign

final class ShaftRouteTool {
    private let overlay=ShaftOverlay()
    private var cachedDesign:VehicleDesign?,cachedLink:ShaftLink?,cachedRun:ShaftRun?
    private struct Drag {
        let link:ShaftLink,index:Int,point:SIMD3<Double>,grab:SIMD2<Double>,before:ShaftRouting?
    }
    private var drag:Drag?

    func install(in view:NSView) {
        overlay.frame=view.bounds;overlay.autoresizingMask=[.width,.height];view.addSubview(overlay)
    }
    func update(_ store:WorkshopStore,_ projection:DeckProjection) {
        if cachedLink != store.routeLink || (store.routeLink != nil && cachedDesign != store.design) {
            cachedLink=store.routeLink;cachedDesign=store.design
            cachedRun=store.routeLink.flatMap{store.design.powertrain.isConnected($0) ? store.design.drivetrainLayout.shaft($0):nil}
        }
        let points=cachedRun?.points.map{projection.screen(V3($0))} ?? []
        if overlay.points != points || overlay.selected != store.routeGuide {
            overlay.points=points;overlay.selected=store.routeGuide;overlay.needsDisplay=true
        }
    }
    func begin(_ p:CGPoint,store:WorkshopStore,projection:DeckProjection) {
        drag=nil;update(store,projection)
        guard let link=store.routeLink,let run=cachedRun else {return}
        let hits=run.guides.indices.compactMap { i -> (Int,CGFloat)? in
            guard let q=overlay.points[i+1] else {return nil}
            return (i,hypot(p.x-q.x,p.y-q.y))
        }
        guard let (i,distance)=hits.min(by:{$0.1<$1.1}),distance<=11 else {return}
        store.routeGuide=i
        let point=run.points[i+1]
        guard let grab=projection.onPlane(p,height:Float(point.y)) else {return}
        drag=Drag(link:link,index:i,point:point,grab:grab,before:store.design.powertrain.shaftRouting)
    }
    func move(_ p:CGPoint,store:WorkshopStore,projection:DeckProjection) {
        guard let drag,store.routeLink==drag.link,store.routeGuide==drag.index,
              let hit=projection.onPlane(p,height:Float(drag.point.y)) else {return}
        let delta=hit-drag.grab
        store.moveShaftJoint(drag.index,to:drag.point+SIMD3(delta.x,0,delta.y))
    }
    func end(_ store:WorkshopStore,undo:UndoManager?) {
        if let drag,store.routeLink==drag.link {store.recordRouteEdit(from:drag.before,undo:undo)}
        drag=nil
    }
}

private final class ShaftOverlay:NSView {
    var points=[CGPoint?](),selected:Int?
    override func hitTest(_ point:NSPoint)->NSView? {nil}
    override var isFlipped:Bool {superview?.isFlipped ?? false}
    override func draw(_ dirtyRect:NSRect) {
        guard points.count>=2 else {return}
        let ink=NSColor(calibratedRed:0.98,green:0.72,blue:0.32,alpha:1)
        let line=NSBezierPath()
        for (a,b) in zip(points,points.dropFirst()) {
            if let a,let b {line.move(to:a);line.line(to:b)}
        }
        NSColor.black.withAlphaComponent(0.65).setStroke();line.lineWidth=3;line.stroke()
        ink.withAlphaComponent(0.8).setStroke();line.lineWidth=1;line.stroke()
        for (i,position) in points.enumerated() {
            guard let p=position else {continue}
            let fixed=i==0 || i==points.count-1
            let radius:CGFloat=fixed ? 3:(selected==i-1 ? 6:4.5)
            let box=NSRect(x:p.x-radius,y:p.y-radius,width:radius*2,height:radius*2)
            let mark=fixed ? NSBezierPath(rect:box):NSBezierPath(ovalIn:box)
            (fixed || selected != i-1 ? NSColor.black:ink).setFill();mark.fill()
            ink.setStroke();mark.lineWidth=1.5;mark.stroke()
        }
    }
}
