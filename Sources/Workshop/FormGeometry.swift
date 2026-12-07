import Foundation
import simd
import BTCore
import BTDesign

enum FormTool: String, CaseIterable { case inspect = "Select", face = "Face", edge = "Edge" }
enum FormOwner: Hashable { case hull, turret(Int) }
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
    var axis:V3 { height ? up : simd_normalize(walls.reduce(.zero){$0+$1.axis}) }
}
struct FormKey: Hashable {
    var owner: FormOwner
    var band: Int
    var side: Int
    var edge: Int?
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
    private static let rectangle:[SIMD2<Float>]=[.init(-1,-1),.init(1,-1),.init(1,1),.init(-1,1)]
    private static let octagon:[SIMD2<Float>]=[.init(-0.60,-1),.init(0.55,-1),.init(1,-0.53),.init(1,0.53),
                                               .init(0.55,1),.init(-0.60,1),.init(-1,0.52),.init(-1,-0.52)]
    private static let hullWalls:[[Wall]]=[[.left],[.front],[.right],[.rear]]
    private static let turretWalls:[[Wall]]=[[.left],[.left,.front],[.front],[.front,.right],[.right],[.right,.rear],[.rear],[.rear,.left]]
    private static func sections(_ d:VehicleDesign,_ owner:FormOwner)->[CrossSection] {
        switch owner {
        case .hull:
            let h=d.hull, l=Float(h.length), w=Float(h.width)
            let belly=Float(h.groundClearance)+BenchVehicle.floor, waist=belly+Float(h.height)*0.54
            var plain=h; plain.form=nil
            let deck=RoofDeck(plain)
            return [.init(rear:l*0.44,front:l*0.42,width:Float(d.lowerHullHalfWidth)*0.88,y:belly),
                    .init(rear:l/2,front:l/2,width:w/2,y:waist),
                    .init(rear:Float(-deck.rear),front:Float(deck.front),width:Float(deck.halfWidth),y:BenchVehicle.deckY(d))]
        case .turret(let i):
            let t=d[mount:i], r=Float(t.ring.diameter/2), shell=t.shell!
            let h=Float(shell.height), tail=Float(shell.bustle), base=(r+0.055)*0.924
            return [.init(rear:base,front:base,width:base,y:0.028),
                    .init(rear:r+0.11+tail,front:r+0.13,width:r+0.08,y:h*0.24),
                    .init(rear:r*0.82+tail*0.8,front:r*0.80,width:r*0.82,y:h)]
        }
    }
    static func rings(_ d:VehicleDesign,_ owner:FormOwner)->[[V3]] {
        let form:BodyForm?, origin:V3, plan:[SIMD2<Float>]
        switch owner {
        case .hull: form=d.hull.form;origin = .zero;plan=rectangle
        case .turret(let i):
            let t=d[mount:i];form=t.shell?.form;plan=octagon
            origin=V3(Float(t.ring.position),BenchVehicle.deckY(d),Float(t.ring.lateral))
        }
        return sections(d,owner).enumerated().map { level, s in s.scale((form ?? BodyForm())[level]).ring(plan,at:origin) }
    }
    /// Ray picking and rendering use the same corners. Lower hull sides and the turret
    /// collar are fixed attachment surfaces in the basic modeller.
    static func faces(_ d:VehicleDesign,cutaway:Bool)->[FormFace] {
        var result=[FormFace]()
        func add(_ owner:FormOwner) {
            let hull=owner == .hull, walls=hull ? hullWalls:turretWalls
            let rings=rings(d,owner), n=walls.count
            for band in 0...1 {
                var low=rings[band], high=rings[band+1]
                if hull && band==0 {
                    for i in high.indices {high[i].z=Float(d.lowerHullHalfWidth)*(high[i].z<0 ? -1:1)}
                }
                for side in 0..<n {
                    let next=(side+1)%n, prev=(side+n-1)%n
                    let lateral=walls[side]==[.left] || walls[side]==[.right]
                    let fixed=hull && band==0 && lateral
                    let levels=(!hull && band==0) ? [1]:[band,band+1]
                    func rule(_ levels:[Int],_ directions:[Wall])->FormChange? {
                        guard !fixed,!levels.isEmpty else {return nil}
                        let valid=directions.filter { !(hull && band==0 && ($0 == .left || $0 == .right)) }
                        return valid.isEmpty ? nil:FormChange(levels:levels,walls:valid)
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
                        face:rule(levels,walls[side]),edges:[corner(prev),rule([band+1],walls[side]),corner(next),
                        rule(levels.contains(band) ? [band]:[],walls[side])],name:name))
                }
                if hull && band==0 {
                    low=high; high=rings[1]
                    for side in [0,2] {
                        let j=(side+1)%n
                        result.append(FormFace(key:.init(owner:owner,band:3,side:side),points:[low[side],high[side],high[j],low[j]],
                            face:nil,edges:Array(repeating:nil,count:4),name:"Shelf"))
                    }
                }
            }
            if !hull || !cutaway {
                result.append(FormFace(key:.init(owner:owner,band:2,side:0),points:rings[2],
                    face:.init(levels:[],walls:[],height:true),edges:walls.map{.init(levels:[2],walls:$0)},name:"Roof"))
            }
            result.append(FormFace(key:.init(owner:owner,band:4,side:0),points:rings[0],face:nil,edges:Array(repeating:nil,count:n),name:"Base"))
        }
        add(.hull)
        for i in 0..<d.mountCount where d[mount:i].shell != nil {add(.turret(i))}
        return result
    }

    /// Apply displacement to the drag-start design so reversing the pointer recovers
    /// its original shape. Both flanks use the same half-width.
    static func edited(_ original:VehicleDesign,face:FormFace,by metres:Double)->VehicleDesign {
        guard metres.isFinite,let rule=face.change,metres != 0 else {return original}
        var d=original
        let owner=face.key.owner
        if case let .turret(i)=owner, !(0..<d.mountCount).contains(i) || d[mount:i].shell==nil {return original}
        if rule.height {
            switch owner {
            case .hull:d.hull.height=min(2.2,max(0.8,d.hull.height+metres))
            case .turret(let i):d[mount:i].shell!.height=min(1.4,max(0.35,d[mount:i].shell!.height+metres))
            }
        } else {
            let base=sections(d,owner)
            var form:BodyForm
            switch owner {case .hull:form=d.hull.form ?? BodyForm();case .turret(let i):form=d[mount:i].shell?.form ?? BodyForm()}
            let delta=metres/sqrt(Double(rule.walls.count))
            for level in rule.levels {
                var row=form[level]
                func adjust(_ v:Double,_ extent:Float)->Double {min(1.55,max(0.55,v+delta/Double(extent)))}
                for wall in rule.walls {
                    switch wall {
                    case .front:row.front=adjust(row.front,base[level].front)
                    case .rear:row.rear=adjust(row.rear,base[level].rear)
                    case .left,.right:
                        row.width=adjust(row.width,base[level].width)
                        if owner == .hull && level==1 {row.width=max(row.width,Double(d.lowerHullHalfWidth)/Double(base[1].width)+0.018)}
                    }
                }
                form[level]=row
            }
            switch owner {case .hull:d.hull.form=form;case .turret(let i):d[mount:i].shell!.form=form}
        }
        if owner == .hull && !d.containMounts() {return original}
        return d
    }
}
