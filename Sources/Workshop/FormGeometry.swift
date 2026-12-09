import Foundation
import simd
import BTCore
import BTDesign

enum FormTool: String, CaseIterable { case inspect = "Select", face = "Face", edge = "Edge" }
enum FormOwner: Hashable { case hull, turret(Int) }
enum CutawayScope: Equatable {
    case closed, hull, turret(Int)
}
enum SplitDirection { case vertical, horizontal }
/// Which way shape edits are copied: across the centreline, so left and right match, and from front to back.
struct MirrorAxes: OptionSet, Hashable {
    let rawValue: Int
    static let sides = MirrorAxes(rawValue:1), ends = MirrorAxes(rawValue:2)
}
/// A shape edit's result. `keys` names the selection again when the edit laid panels over a plain shape or added seams.
struct FormEdit { var design: VehicleDesign; var keys: [FormKey]? }

enum Wall: Int, Hashable {
    case front, rear, left, right
    var axis: V3 {
        switch self {case .front:return V3(1,0,0);case .rear:return V3(-1,0,0)
        case .left:return V3(0,0,-1);case .right:return V3(0,0,1)}
    }
}
struct FormChange {
    let levels: [Int], walls: [Wall]
    var height = false
    var gridVertices: [SIMD2<Int>]?
    var direction: V3?
    var axis:V3 { if let direction {return direction}; return height ? up : simd_normalize(walls.reduce(.zero){$0+$1.axis}) }
}
struct FormKey: Hashable {
    var owner: FormOwner
    var band: Int
    var side: Int
    var edge: Int?
    var gridRow: Int?
    var gridColumn: Int?
    func samePanel(_ other:Self)->Bool {
        owner==other.owner && band==other.band && side==other.side && gridRow==other.gridRow && gridColumn==other.gridColumn
    }
}
struct FormFace {
    var key: FormKey
    let points: [V3]
    var face: FormChange?
    var edges: [FormChange?]
    let name: String
    var change:FormChange? { key.edge.map {edges[$0]} ?? face }
    var outline:[V3] {
        guard let i=key.edge else {return points}
        return [points[i],points[(i+1)%points.count]]
    }
    var center:V3 { outline.reduce(.zero,+)/Float(outline.count) }
}
private struct CrossSection {
    var rear,front,width,y: Float
    func ring(_ plan:[SIMD2<Float>],at c:V3) -> [V3] {
        plan.map { c+V3($0.x*($0.x<0 ? rear:front),y,$0.y*width) }
    }
    func scale(_ s:FormSection)->Self {
        Self(rear:rear*Float(s.rear),front:front*Float(s.front),width:width*Float(s.width),y:y)
    }
}

enum FormGeometry {
    private static let rectangle=TurretShell.rectanglePlan.map(SIMD2<Float>.init)
    private static let octagon=TurretShell.octagonPlan.map(SIMD2<Float>.init)
    private static let hullWalls:[[Wall]]=[[.left],[.front],[.right],[.rear]]
    private static let turretWalls:[[Wall]]=[[.left],[.left,.front],[.front],[.front,.right],[.right],[.right,.rear],[.rear],[.rear,.left]]
    private static func sections(_ d:VehicleDesign,_ owner:FormOwner)->[CrossSection] {
        switch owner {
        case .hull:
            let h=d.hull, l=Float(h.length), w=Float(h.upperWidth)
            let belly=Float(h.groundClearance)+BenchVehicle.floor, waist=belly+Float(h.height*d.shoulderFraction)
            var plain=h; plain.width=h.upperWidth;plain.overhang=0;plain.form=nil
            let deck=RoofDeck(plain)
            return [.init(rear:l*0.44,front:l*0.42,width:Float(d.stockTubWidth)*0.88,y:belly),
                    .init(rear:l/2,front:l/2,width:w/2,y:waist),
                    .init(rear:Float(-deck.rear),front:Float(deck.front),width:Float(deck.halfWidth),y:BenchVehicle.deckY(d))]
        case .turret(let i):
            let t=d[mount:i]
            return t.shell!.stations(ringRadius:t.ring.diameter/2).map { .init(rear:Float($0.rear),front:Float($0.front),width:Float($0.width),y:Float($0.y)) }
        }
    }
    static func rings(_ d:VehicleDesign,_ owner:FormOwner)->[[V3]] {
        let form:BodyForm?, origin:V3, plan:[SIMD2<Float>]
        switch owner {
        case .hull: form=d.hull.form;origin = .zero;plan=rectangle
        case .turret(let i):
            let t=d[mount:i];form=t.shell?.form;plan=t.shell?.straightSides == true ? rectangle:octagon
            origin=V3(Float(t.ring.position),BenchVehicle.deckY(d),Float(t.ring.lateral))
        }
        return sections(d,owner).enumerated().map { level, s in s.scale((form ?? BodyForm())[plan==rectangle && owner != .hull && level==1 ? 2:level]).ring(plan,at:origin) }
    }
    /// Ray picking and rendering share corners. The turret collar stays fixed to its ring.
    static func form(_ d:VehicleDesign,_ owner:FormOwner)->BodyForm {
        switch owner {case .hull:return d.hull.form ?? BodyForm();case .turret(let i):return d[mount:i].shell?.form ?? BodyForm()}
    }
    static func write(_ form:BodyForm,to d:inout VehicleDesign,_ owner:FormOwner) {
        switch owner {case .hull:d.hull.form=form;case .turret(let i):d[mount:i].shell?.form=form}
    }
    static func faces(_ d:VehicleDesign,cutaway:Bool)->[FormFace] { faces(d,scope:cutaway ? .hull:.closed) }
    static func faces(_ d:VehicleDesign,scope:CutawayScope)->[FormFace] {
        var result=[FormFace]()
        func add(_ owner:FormOwner) {
            let hull=owner == .hull
            let rings=rings(d,owner), n=rings[0].count, simple = !hull && rings.count==2
            let walls=n==4 ? hullWalls:turretWalls
            let open = hull ? scope == .hull : { if case .turret(let i)=owner {return scope == .turret(i)};return false }()
            if let grid=form(d,owner).grid {
                result += gridFaces(d,owner,grid,open:open)
                return
            }
            for band in 0..<(rings.count-1) {
                var low=rings[band], high=rings[band+1]
                if hull && band==0 {
                    for i in high.indices {high[i].z=Float(d.lowerHullHalfWidth)*(high[i].z<0 ? -1:1)}
                }
                for side in 0..<n {
                    let next=(side+1)%n, prev=(side+n-1)%n
                    let upper=simple ? 2:band+1
                    let levels=simple ? [0,2]:(!hull && band==0) ? [1]:[band,upper]
                    func rule(_ levels:[Int],_ directions:[Wall])->FormChange? {
                        levels.isEmpty ? nil:FormChange(levels:levels,walls:directions)
                    }
                    func corner(_ adjacent:Int)->FormChange? {
                        rule(levels,walls[side]+walls[adjacent].filter{!walls[side].contains($0)})
                    }
                    let key=FormKey(owner:owner,band:band,side:side)
                    let name:String
                    if walls[side].count>1 { name="Cheek" }
                    else if walls[side]==[.front] {name=hull ? (band==0 ? "Lower glacis":"Upper glacis"):"Front"}
                    else if walls[side]==[.rear] {name="Rear"} else {name="Flank"}
                    result.append(FormFace(key:key,points:[low[side],high[side],high[next],low[next]],
                        face:rule(levels,walls[side]),edges:[corner(prev),rule([upper],walls[side]),corner(next),
                        rule(levels.contains(band) ? [band]:[],walls[side])],name:name))
                }
                if hull && band==0 {
                    low=high; high=rings[1]
                    for side in [0,2] {
                        let j=(side+1)%n
                        result.append(FormFace(key:.init(owner:owner,band:3,side:side),points:[low[side],high[side],high[j],low[j]],
                            face:.init(levels:[1],walls:[],height:true),edges:[nil, .init(levels:[1],walls:walls[side]),nil,nil],name:"Shelf"))
                    }
                }
            }
            if !open {
                result.append(FormFace(key:.init(owner:owner,band:2,side:0),points:rings.last!,
                    face:.init(levels:[],walls:[],height:true),edges:walls.map{.init(levels:[2],walls:$0)},name:"Roof"))
            }
            if open && !hull {return}
            result.append(FormFace(key:.init(owner:owner,band:4,side:0),points:rings[0],face:nil,edges:Array(repeating:nil,count:n),name:"Base"))
        }
        add(.hull)
        for i in 0..<d.mountCount where scope != .hull && d[mount:i].shell != nil {add(.turret(i))}
        return result
    }

    /// Apply displacement to the drag-start design so reversing the pointer recovers its original shape.
    static func edited(_ original:VehicleDesign,face:FormFace,by metres:Double,mirror:MirrorAxes = .sides)->VehicleDesign {
        edited(original,faces:[face],by:metres,mirror:mirror).design
    }
    /// Moves every selected face or edge, and each one's mirror image, by the same distance along its own direction.
    /// Faces of a plain shape share their walls' reach, so a one-sided change lays panels over the shape first and
    /// names the selection again on those panels.
    static func edited(_ original:VehicleDesign,faces chosen:[FormFace],by metres:Double,mirror:MirrorAxes)->FormEdit {
        let unchanged=FormEdit(design:original,keys:nil)
        guard metres.isFinite,metres != 0,let owner=chosen.first?.key.owner else {return unchanged}
        if case let .turret(i)=owner, !(0..<original.mountCount).contains(i) || original[mount:i].shell==nil {return unchanged}
        var d=original, keys:[FormKey]?
        var selected=chosen.filter { $0.key.owner==owner && $0.change != nil }
        var targets=mirrored(selected,among:faces(d,scope:.closed),in:d,mirror:mirror)
        let oneSided=targets.contains { f in
            guard let walls=f.change?.walls,walls.contains(where:{[.left,.right].contains($0)}) else {return false}
            let twin=reflected(f.key,frontToBack:false,in:d)
            return !targets.contains { $0.key==twin }
        }
        if form(d,owner).grid==nil && oneSided {
            d=paneled(d,owner)
            let all=faces(d,scope:.closed), mapped=selected.map { paneledKey($0.key) }
            selected=mapped.compactMap { lookup($0,in:all) }
            guard selected.count==mapped.count else {return unchanged}
            keys=mapped
            targets=mirrored(selected,among:all,in:d,mirror:mirror)
        }
        var heights=[[Int]]()
        for f in targets { if let rule=f.change,rule.height,rule.gridVertices==nil,!heights.contains(rule.levels) {heights.append(rule.levels)} }
        for levels in heights {
            switch owner {
            case .hull:
                if levels == [1] {
                    var form=d.hull.form ?? BodyForm()
                    form.shoulderHeight=min(0.85,max(0.20,d.shoulderFraction+metres/d.hull.height))
                    d.hull.form=form
                } else {d.hull.height=min(2.2,max(0.8,d.hull.height+metres))}
            case .turret(let i):d[mount:i].shell!.height=min(1.4,max(0.35,d[mount:i].shell!.height+metres))
            }
        }
        var directions=[SIMD2<Int>:[V3]]()
        for f in targets {
            guard let rule=f.change,let vertices=rule.gridVertices else {continue}
            let n=rule.axis
            for v in vertices where !(directions[v] ?? []).contains(where:{simd_dot($0,n)>0.9999}) {directions[v,default:[]].append(n)}
        }
        if !directions.isEmpty {
            guard let moved=moveGrid(d,owner,moves:directions.mapValues {offset($0,Float(metres))}) else {return unchanged}
            d=moved
        }
        let walls=targets.filter { $0.change.map { !$0.height && $0.gridVertices==nil } ?? false }
        if !walls.isEmpty {d=reached(d,owner,walls,by:metres)}
        if owner == .hull && !d.containMounts() {return unchanged}
        return FormEdit(design:d,keys:keys)
    }

    /// The displacement that moves every plane through a corner by `distance` along its own normal: the least change
    /// that does so when the planes cannot all be met.
    static func offset(_ normals:[V3],_ distance:Float)->V3 {
        if normals.count==1 {return normals[0]*distance}
        var a:Float=0,b:Float=0,c:Float=0,sum=V3.zero
        for n in normals {a+=n.x*n.x;b+=n.x*n.z;c+=n.z*n.z;sum+=n}
        let mean=(a+c)/2, spread=sqrt(max(0,mean*mean-(a*c-b*b)))
        let large=mean+spread, small=mean-spread
        var first=abs(b)>1e-7 ? V3(large-c,0,b):(a>=c ? V3(1,0,0):V3(0,0,1))
        first=simd_normalize(first)
        let second=V3(-first.z,0,first.x)
        var result=V3.zero
        for (value,axis) in [(large,first),(small,second)] where value>large*1e-4 {result+=axis*(simd_dot(axis,sum)*distance/value)}
        return result
    }

    /// Changes the reach of a plain shape's walls. Left and right share a reach; where several selected walls change the
    /// same reach, the largest change wins rather than adding up.
    private static func reached(_ original:VehicleDesign,_ owner:FormOwner,_ walls:[FormFace],by metres:Double)->VehicleDesign {
        enum Reach:Hashable {case front(Int),rear(Int),width(Int),innerBelt,overhang}
        var d=original, changes=[Reach:Double]()
        for f in walls {
            guard let rule=f.change else {continue}
            let delta=metres/sqrt(Double(rule.walls.count))
            for level in rule.levels {
                for wall in rule.walls {
                    let reach:Reach
                    switch wall {
                    case .front:reach = .front(level)
                    case .rear:reach = .rear(level)
                    case .left,.right:
                        if owner == .hull && f.key.band==0 && level==1 {reach = .innerBelt}
                        else if owner == .hull && level==1 {reach = .overhang}
                        else {reach = .width(level)}
                    }
                    if abs(delta)>abs(changes[reach] ?? 0) {changes[reach]=delta}
                }
            }
        }
        var base=sections(d,owner)
        if base.count==2 {base.insert(base[1],at:1)}
        var form=form(d,owner)
        func adjust(_ v:Double,_ extent:Float,_ delta:Double)->Double {min(1.55,max(0.55,v+delta/Double(extent)))}
        for (reach,delta) in changes {
            switch reach {
            case .front(let l):form[l].front=adjust(form[l].front,base[l].front,delta)
            case .rear(let l):form[l].rear=adjust(form[l].rear,base[l].rear,delta)
            case .width(let l):form[l].width=adjust(form[l].width,base[l].width,delta)
            case .innerBelt:form.innerBeltWidth=min(2.5,max(0.40,(form.innerBeltWidth ?? 1)+delta/d.stockTubWidth))
            case .overhang:d.sponsonOverhang=min(1.4,max(0,d.sponsonOverhang+delta))
            }
        }
        // A shelf-edge drag leaves the roof edge in place. A whole upper flank moves both.
        if owner == .hull && d.sponsonOverhang != original.sponsonOverhang {
            form.crown.width *= original.hull.upperWidth/d.hull.upperWidth
        }
        write(form,to:&d,owner)
        return d
    }
}
