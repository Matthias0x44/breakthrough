import BTCore
import BTDesign
import simd

extension FormGeometry {
    static func scale(_ d:VehicleDesign,_ owner:FormOwner)->SIMD2<Float> {
        switch owner {
        case .hull: return SIMD2(Float(d.hull.length/2),Float(d.stockTubWidth))
        case .turret(let i): return SIMD2(repeating:Float(d[mount:i].ring.diameter/2))
        }
    }
    static func cage(_ d:VehicleDesign,_ owner:FormOwner)->[[V3]] {
        var rings=rings(d,owner)
        if owner == .hull {
            rings.insert(rings[1].map { V3($0.x,$0.y,copysign(Float(d.lowerHullHalfWidth),$0.z)) },at:1)
        }
        return rings
    }
    static func expanded(_ d:VehicleDesign,_ owner:FormOwner,_ grid:PanelGrid)->[[V3]] {
        let base=cage(d,owner), size=scale(d,owner)
        return grid.rows.enumerated().map { i,v in
            let low=min(Int(v),base.count-2), high=low+1
            return grid.columns.enumerated().map { j,u in
                let left=Int(u), right=(left+1)%grid.sides
                func point(_ row:Int)->V3 {
                    let a=base[row][left]
                    return a+(base[row][right]-a)*Float(u-Double(left))
                }
                let shift=SIMD2<Float>(grid.shifts[i][j])*size
                let a=point(low)
                return a+(point(high)-a)*Float(v-Double(low))+V3(shift.x,0,shift.y)
            }
        }
    }
    static func split(_ original:VehicleDesign,face:FormFace,direction:SplitDirection,mirror:MirrorAxes = .sides)->VehicleDesign {
        split(original,faces:[face],direction:direction,mirror:mirror).design
    }
    /// Halves every selected wall panel, and each seam's mirror images. Each face's first half stays selected.
    static func split(_ original:VehicleDesign,faces chosen:[FormFace],direction:SplitDirection,mirror:MirrorAxes)->FormEdit {
        let unchanged=FormEdit(design:original,keys:nil)
        guard let owner=chosen.first?.key.owner,
              chosen.allSatisfy({$0.key.owner==owner && $0.key.edge==nil && [0,1].contains($0.key.band)}) else {return unchanged}
        let base=cage(original,owner)
        var form=form(original,owner)
        var grid=form.grid ?? PanelGrid(sides:base[0].count,bands:base.count-1)
        let keys=chosen.map { paneledKey($0.key) }
        guard keys.allSatisfy({grid.rows.indices.dropLast().contains($0.gridRow!) && grid.columns.indices.contains($0.gridColumn!)}) else {return unchanged}
        let corners=keys.map { (u:grid.columns[$0.gridColumn!],v:grid.rows[$0.gridRow!]) }
        var cuts=[Double]()
        func add(_ x:Double) { if !cuts.contains(where:{abs($0-x)<1e-9}) {cuts.append(x)} }
        for key in keys {
            let i=key.gridRow!, j=key.gridColumn!
            switch direction {
            case .vertical:
                let end=j+1<grid.columns.count ? grid.columns[j+1]:Double(grid.sides)
                guard end-grid.columns[j]>=0.0625 else {return unchanged}
                for u in reflections((grid.columns[j]+end)/2,sides:grid.sides,mirror:mirror) where grid.column(at:u)==nil {add(u)}
            case .horizontal:
                guard grid.rows[i+1]-grid.rows[i]>=0.0625 else {return unchanged}
                add((grid.rows[i]+grid.rows[i+1])/2)
            }
        }
        switch direction {
        case .vertical:
            guard grid.columns.count+cuts.count<=64 else {return unchanged}
            for u in cuts {grid.splitColumn(at:u)}
        case .horizontal:
            guard grid.rows.count+cuts.count<=24 else {return unchanged}
            for v in cuts {grid.splitRow(at:v)}
        }
        form.grid=grid
        var d=original;write(form,to:&d,owner)
        let moved=zip(keys,corners).map { key,c -> FormKey in
            var k=key;k.gridRow=grid.rows.firstIndex(of:c.v);k.gridColumn=grid.column(at:c.u);return k
        }
        return FormEdit(design:d,keys:moved)
    }
    /// A perimeter position and its reflections under the chosen mirroring.
    static func reflections(_ u:Double,sides:Int,mirror:MirrorAxes)->[Double] {
        var result=[u]
        if mirror.contains(.sides) {result.append(PanelGrid.reflection(u,sides:sides,frontToBack:false))}
        if mirror.contains(.ends) {result+=result.map {PanelGrid.reflection($0,sides:sides,frontToBack:true)}}
        return result
    }
    static func merging(_ d:VehicleDesign,_ key:FormKey,mirror:MirrorAxes = .sides)->VehicleDesign? { merging(d,[key],mirror:mirror) }
    /// Only player-added seams can be dissolved, with their mirror images. The surrounding stations retain their shapes.
    static func merging(_ d:VehicleDesign,_ keys:[FormKey],mirror:MirrorAxes)->VehicleDesign? {
        guard let owner=keys.first?.owner else {return nil}
        var form=form(d,owner)
        guard var grid=form.grid else {return nil}
        var columns=[Double](), rows=[Double]()
        for key in keys where key.owner==owner {
            guard let i=key.gridRow,let j=key.gridColumn,let edge=key.edge,grid.columns.indices.contains(j),grid.rows.indices.dropLast().contains(i) else {continue}
            if edge==0 || edge==2 {
                let u=grid.columns[(j+(edge==2 ? 1:0))%grid.columns.count]
                guard u != u.rounded() else {continue}
                for p in reflections(u,sides:grid.sides,mirror:mirror) {
                    if let c=grid.column(at:p),!columns.contains(grid.columns[c]) {columns.append(grid.columns[c])}
                }
            } else {
                let v=grid.rows[i+(edge==1 ? 1:0)]
                if v != v.rounded() && !rows.contains(v) {rows.append(v)}
            }
        }
        guard !columns.isEmpty || !rows.isEmpty else {return nil}
        for u in columns {grid.removeColumn(u)}
        for v in rows {grid.removeRow(v)}
        let plain=grid.columns.count==grid.sides && grid.rows.allSatisfy{$0==$0.rounded()} && grid.shifts.allSatisfy{$0.allSatisfy{$0 == .zero}}
        form.grid=plain ? nil:grid
        var result=d;write(form,to:&result,owner)
        guard owner != .hull || result.containMounts() else {return nil}
        return result
    }

    /// A plain shape's own key on the panels that reproduce it.
    static func paneledKey(_ key:FormKey)->FormKey {
        guard key.gridRow==nil,![2,4].contains(key.band) else {return key}
        var k=key
        k.gridRow=key.owner == .hull ? [0:0,1:2,3:1][key.band] ?? key.band:key.band
        k.gridColumn=key.side
        return k
    }
    /// The same shape laid out as panels with no shifts, so any corner can then move alone.
    static func paneled(_ d:VehicleDesign,_ owner:FormOwner)->VehicleDesign {
        var form=form(d,owner)
        guard form.grid==nil else {return d}
        let base=cage(d,owner)
        form.grid=PanelGrid(sides:base[0].count,bands:base.count-1)
        var result=d;write(form,to:&result,owner)
        return result
    }
    static func lookup(_ key:FormKey,in faces:[FormFace])->FormFace? {
        guard var f=faces.first(where:{$0.key.samePanel(key)}) else {return nil}
        if let e=key.edge,!f.edges.indices.contains(e) {return nil}
        f.key.edge=key.edge
        return f.change == nil ? nil:f
    }
    /// The face or edge that mirrors this one, across the centreline or from front to back. Panels only mirror when
    /// their seams do; a plain shape always has a twin.
    static func reflected(_ key:FormKey,frontToBack:Bool,in d:VehicleDesign)->FormKey? {
        var k=key
        func flip(_ e:Int?)->Int? { e.map {[2,1,0,3][$0]} }
        if let grid=form(d,key.owner).grid {
            let n=grid.sides
            func span(_ j:Int)->(Double,Double) { (grid.columns[j],j+1<grid.columns.count ? grid.columns[j+1]:Double(n)) }
            func twin(_ j:Int)->Int? {
                guard grid.columns.indices.contains(j) else {return nil}
                let (a,b)=span(j)
                guard let m=grid.column(at:PanelGrid.reflection(b,sides:n,frontToBack:frontToBack)) else {return nil}
                let gap=abs(span(m).1-PanelGrid.reflection(a,sides:n,frontToBack:frontToBack))
                return gap<1e-9 || abs(gap-Double(n))<1e-9 ? m:nil
            }
            if let j=key.gridColumn {
                guard let m=twin(j) else {return nil}
                k.gridColumn=m;k.side=Int(grid.columns[m]);k.edge=flip(key.edge)
            } else if key.band==2,let e=key.edge {
                guard let m=twin(e) else {return nil}
                k.edge=m
            }
            return k
        }
        let n=cage(d,key.owner)[0].count
        func side(_ s:Int)->Int { Int(PanelGrid.reflection(Double(s+1),sides:n,frontToBack:frontToBack).rounded())%n }
        switch key.band {
        case 2:k.edge=key.edge.map(side)
        case 4:break
        default:k.side=side(key.side);k.edge=flip(key.edge)
        }
        return k
    }
    /// The selection with every mirror image that exists among `faces`, each once, the selection first.
    static func mirrored(_ selected:[FormFace],among faces:[FormFace],in d:VehicleDesign,mirror:MirrorAxes)->[FormFace] {
        var result=selected
        func add(_ key:FormKey?) {
            guard let key,!result.contains(where:{$0.key==key}),let f=lookup(key,in:faces) else {return}
            result.append(f)
        }
        for f in selected {
            let side=mirror.contains(.sides) ? reflected(f.key,frontToBack:false,in:d):nil
            let end=mirror.contains(.ends) ? reflected(f.key,frontToBack:true,in:d):nil
            add(side);add(end)
            if mirror == [.sides,.ends] {
                add(side.flatMap {reflected($0,frontToBack:true,in:d)} ?? end.flatMap {reflected($0,frontToBack:false,in:d)})
            }
        }
        return result
    }
    /// A turret panel is named for the way it faces, so angled plates read as cheeks whatever seams made them.
    static func turretPanel(_ direction:V3)->String {
        let angle=abs(atan2(direction.z,direction.x))*180 / .pi
        return angle<=22.5 ? "Front":angle<67.5 ? "Cheek":angle<=112.5 ? "Flank":angle<157.5 ? "Rear corner":"Rear"
    }
    static func gridFaces(_ d:VehicleDesign,_ owner:FormOwner,_ grid:PanelGrid,open:Bool)->[FormFace] {
        let points=expanded(d,owner,grid),hull=owner == .hull
        var faces=[FormFace]()
        for i in 0..<points.count-1 {
            let section=Int(grid.rows[i]), shelf=hull && section==1,band=hull ? [0,3,1][section]:section
            for j in grid.columns.indices {
                let k=(j+1)%grid.columns.count
                let corners=[SIMD2(i,j),SIMD2(i+1,j),SIMD2(i+1,k),SIMD2(i,k)]
                let quad=corners.map {points[$0.x][$0.y]}
                let across=quad[3]-quad[0]
                // A horizontal plan normal keeps dragging in the plane of each station.
                let direction=unit(V3(across.z,0,-across.x))
                let side=Int(grid.columns[j])
                if shelf && (side==1 || side==3) {continue}
                func rule(_ indices:[SIMD2<Int>])->FormChange {
                    FormChange(levels:[],walls:[],gridVertices:indices,direction:direction)
                }
                let vertical=FormChange(levels:[1],walls:[],height:true)
                let name=shelf ? "Shelf":hull ? ["Flank",section==0 ? "Lower glacis":"Upper glacis","Flank","Rear"][side]:turretPanel(direction)
                let key=FormKey(owner:owner,band:band,side:side,gridRow:i,gridColumn:j)
                faces.append(FormFace(key:key,points:quad,face:shelf ? vertical:rule(corners),
                                      edges:(0..<4).map { rule([corners[$0],corners[($0+1)%4]]) },name:name))
            }
        }
        let last=points.count-1
        if !open {
            let roof=points[last]
            let edges:[FormChange?]=grid.columns.indices.map { j in
                let k=(j+1)%roof.count, v=roof[k]-roof[j]
                return FormChange(levels:[],walls:[],gridVertices:[SIMD2(last,j),SIMD2(last,k)],direction:unit(V3(v.z,0,-v.x)))
            }
            faces.append(FormFace(key:.init(owner:owner,band:2,side:0),points:roof,
                                  face:.init(levels:[],walls:[],height:true),edges:edges,name:"Roof"))
        }
        if hull || !open {
            faces.append(FormFace(key:.init(owner:owner,band:4,side:0),points:points[0],face:nil,edges:Array(repeating:nil,count:grid.columns.count),name:"Base"))
        }
        return faces
    }
    /// Moves panel corners by the given displacements. Nil if the result would fold the shape over itself or leave a
    /// turret ring uncovered by the hull.
    static func moveGrid(_ original:VehicleDesign,_ owner:FormOwner,moves displacements:[SIMD2<Int>:V3])->VehicleDesign? {
        var form=form(original,owner)
        guard var grid=form.grid else {return nil}
        let size=scale(original,owner)
        var moves=displacements.mapValues { SIMD2<Double>(SIMD2($0.x,$0.z)/size) }
        // Both edges of the shelf travel with the tub. A change at the outer edge alone
        // still controls the overhang independently.
        if owner == .hull,let inner=grid.rows.firstIndex(of:1),let outer=grid.rows.firstIndex(of:2) {
            for (point,change) in Array(moves) where point.x==inner {
                moves[SIMD2(outer,point.y)]=change
            }
        }
        for (point,change) in moves {
            guard grid.shifts.indices.contains(point.x),grid.shifts[point.x].indices.contains(point.y) else {return nil}
            grid.shifts[point.x][point.y] += change
        }
        let rings=expanded(original,owner,grid)
        var origin=V3.zero
        if case .turret(let i)=owner {let r=original[mount:i].ring;origin=V3(Float(r.position),0,Float(r.lateral))}
        // Preserve radial order, including at inward folds, to keep caps simple and pickable.
        for ring in rings {
            for j in ring.indices {
                let a=ring[j]-origin,b=ring[(j+1)%ring.count]-origin
                guard a.x*b.z-a.z*b.x>0.0001 else {return nil}
            }
        }
        if owner == .hull,let inner=grid.rows.firstIndex(of:1), let outer=grid.rows.firstIndex(of:2) {
            for j in grid.columns.indices {
                guard abs(rings[outer][j].z)+0.0001>=abs(rings[inner][j].z) else {return nil}
            }
        }
        form.grid=grid
        var d=original;write(form,to:&d,owner)
        if owner == .hull && !d.containMounts() {return nil}
        return d
    }
}
