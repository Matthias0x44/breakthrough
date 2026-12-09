import Foundation
import simd
import BTCore
import BTDesign

private func require(_ condition: Bool,_ message: @autoclosure () -> String) throws {
    if !condition { throw RangeError.message(message()) }
}
private func near(_ a: V3,_ b: V3,_ tolerance: Float = 0.0005) -> Bool { simd_distance(a,b) < tolerance }

/// Mirroring copies an edit to each twin face, a selection of several faces moves each corner once, and a one-sided
/// edit on a plain shape lays panels over it first.
func checkMirroredShaping(in directory: URL) throws -> String {
    let both: MirrorAxes = [.sides,.ends]
    func panel(_ d: VehicleDesign,_ owner: FormOwner,u: Double,row: Int) throws -> FormFace {
        guard let grid = FormGeometry.form(d,owner).grid,let j = grid.column(at:u),
              let f = FormGeometry.faces(d,scope:.closed).first(where:{ $0.key.owner == owner && $0.key.gridRow == row && $0.key.gridColumn == j })
        else { throw RangeError.message("No panel at \(u) in row \(row).") }
        return f
    }
    func corner(_ d: VehicleDesign,_ u: Double,_ row: Int) -> V3 {
        let grid = FormGeometry.form(d,.hull).grid!
        return FormGeometry.expanded(d,.hull,grid)[row][grid.column(at:u)!]
    }

    // Two mirrored splits of the left upper flank cut all four quarters of the hull alike.
    let base = VehicleDesign()
    let flank = FormGeometry.faces(base,scope:.closed).first { $0.key.owner == .hull && $0.key.band == 1 && $0.key.side == 0 }!
    var hull = FormGeometry.split(base,faces:[flank],direction:.vertical,mirror:both).design
    try require(FormGeometry.form(hull,.hull).grid?.columns == [0,0.5,1,2,2.5,3],"A mirrored split did not cut both flanks once.")
    let halved = FormGeometry.split(hull,faces:[try panel(hull,.hull,u:0,row:2)],direction:.vertical,mirror:both)
    hull = halved.design
    try require(FormGeometry.form(hull,.hull).grid?.columns == [0,0.25,0.5,0.75,1,2,2.25,2.5,2.75,3],
                "A split was not copied to all four quarters: \(FormGeometry.form(hull,.hull).grid!.columns).")
    try require(halved.keys?.first?.gridColumn == 0,"A split did not keep its first half selected.")

    // Moving one panel moves its three mirror images by the same distance, reflected.
    let quarter = try panel(hull,.hull,u:0.25,row:2)
    let mirrored = FormGeometry.edited(hull,faces:[quarter],by:0.1,mirror:both).design
    for row in [2,3] {
        let moved = corner(mirrored,0.25,row)-corner(hull,0.25,row)
        try require(near(moved,V3(0,0,-0.1)),"The picked panel moved by \(moved).")
        try require(near(corner(mirrored,2.75,row)-corner(hull,2.75,row),V3(0,0,0.1)) &&
                    near(corner(mirrored,0.75,row)-corner(hull,0.75,row),V3(0,0,-0.1)) &&
                    near(corner(mirrored,2.25,row)-corner(hull,2.25,row),V3(0,0,0.1)),"A mirror image did not follow the picked panel.")
        try require(near(corner(mirrored,0.5,row)-corner(hull,0.5,row),V3(0,0,-0.1)),"A corner shared with a mirror image moved twice.")
        try require(near(corner(mirrored,0,row),corner(hull,0,row)) && near(corner(mirrored,1,row),corner(hull,1,row)),"An unselected corner moved.")
    }
    let alone = FormGeometry.edited(hull,faces:[quarter],by:0.1,mirror:[]).design
    try require(near(corner(alone,2.75,2),corner(hull,2.75,2)) && near(corner(alone,0.75,2),corner(hull,0.75,2)) &&
                !near(corner(alone,0.25,2),corner(hull,0.25,2)),"Unmirrored edits still reached the other panels.")

    // Two neighbouring panels in one plane share a corner that moves once; a flank and the glacis meet at a corner that
    // moves so both plates stand off by the same distance.
    let pair = FormGeometry.edited(hull,faces:[quarter,try panel(hull,.hull,u:0.5,row:2)],by:0.1,mirror:[]).design
    try require(near(corner(pair,0.5,2)-corner(hull,0.5,2),V3(0,0,-0.1)),"Two selected neighbours moved their shared corner twice.")
    let nose = FormGeometry.edited(hull,faces:[try panel(hull,.hull,u:0.75,row:2),try panel(hull,.hull,u:1,row:2)],by:0.1,mirror:[]).design
    let tip = corner(nose,1,2)-corner(hull,1,2)
    try require(abs(tip.x-0.1)<0.0005 && abs(tip.z+0.1)<0.0005,"A flank and glacis selected together met at \(tip).")
    try require(near(corner(nose,2,2)-corner(hull,2,2),V3(0.1,0,0)),"The far glacis corner moved off the glacis normal.")

    // On a plain turret, front-to-back mirroring pushes the rear out with the front.
    var turret = VehicleDesign()
    try require(turret.addCutout(),"The mirroring fixture has no cutout.")
    turret[mount:0].shell = TurretShell()
    let owner = FormOwner.turret(0)
    let front = FormGeometry.faces(turret,scope:.closed).first { $0.key.owner == owner && $0.key.band == 0 && $0.key.side == 1 }!
    let ends = FormGeometry.edited(turret,faces:[front],by:0.1,mirror:.ends).design
    let before = FormGeometry.rings(turret,owner).last!, after = FormGeometry.rings(ends,owner).last!
    try require(abs(after[1].x-before[1].x-0.1)<0.0005 && abs(before[0].x-after[0].x-0.1)<0.0005,"Front-to-back mirroring did not move the rear plate.")
    try require(FormGeometry.form(ends,owner).grid == nil,"A mirrored edit on a plain shape laid panels.")

    // Unmirrored, a plain hull's flank moves alone once panels are laid; mirrored, it stays plain.
    let lower = FormGeometry.faces(base,scope:.closed).first { $0.key.owner == .hull && $0.key.band == 0 && $0.key.side == 0 }!
    let symmetric = FormGeometry.edited(base,faces:[lower],by:0.1,mirror:.sides)
    try require(symmetric.keys == nil && symmetric.design.hull.form?.grid == nil,"A mirrored flank edit laid panels.")
    let lopsided = FormGeometry.edited(base,faces:[lower],by:0.1,mirror:[])
    guard let grid = lopsided.design.hull.form?.grid,let key = lopsided.keys?.first else { throw RangeError.message("A one-sided edit did not lay panels.") }
    let rows = FormGeometry.expanded(lopsided.design,.hull,grid), stock = FormGeometry.cage(base,.hull)
    try require(key.gridRow == 0 && key.gridColumn == 0 && FormGeometry.lookup(key,in:FormGeometry.faces(lopsided.design,scope:.closed)) != nil,
                "A one-sided edit lost its selection.")
    try require(abs(rows[0][0].z-stock[0][0].z+0.1)<0.0005 && near(rows[0][2],stock[0][2]) && near(rows[0][3],stock[0][3]),
                "A one-sided edit moved the other flank.")

    // Undoing a reshape restores the old shell; dissolving a mirrored seam takes its twins with it.
    let dissolved = FormGeometry.merging(hull,[FormKey(owner:.hull,band:1,side:0,edge:2,gridRow:2,gridColumn:0)],mirror:both)
    try require(dissolved.flatMap { FormGeometry.form($0,.hull).grid?.columns } == [0,0.5,1,2,2.5,3],"Dissolving a seam left its mirror images.")

    // Picking: Shift adds a face, Shift again takes it away, and a drag on one of several moves them all.
    let store = WorkshopStore(library:DesignLibrary(directory:directory.appendingPathComponent("Mirror checks/Vehicles")))
    store.formTool = .face; store.mirror = []
    let projection = DeckProjection(camera:WorkshopCamera().camera(lensShift:0.08),size:CGSize(width:1000,height:650),flipped:false)
    let picker = FormPicking(faces:FormGeometry.faces(store.design,cutaway:false),design:store.design,projection:projection)
    let visible = [FormKey(owner:.hull,band:1,side:1),FormKey(owner:.hull,band:2,side:0)].compactMap { key -> (FormKey,CGPoint)? in
        guard let f = picker.lookup(key),let p = projection.screen(f.center),picker.pick(p,tool:.face)?.key == key else { return nil }
        return (key,p)
    }
    try require(visible.count == 2,"The glacis and roof are not both pickable from the home view.")
    _ = FormDrag.begin(at:visible[0].1,picker:picker,store:store)
    _ = FormDrag.begin(at:visible[1].1,picker:picker,store:store,adding:true)
    try require(store.formKeys == [visible[1].0,visible[0].0],"Shift-click did not add a face: \(store.formKeys).")
    _ = FormDrag.begin(at:visible[1].1,picker:picker,store:store,adding:true)
    try require(store.formKeys == [visible[0].0],"Shift-click did not take a face away.")
    _ = FormDrag.begin(at:visible[1].1,picker:picker,store:store,adding:true)
    let start = store.design
    guard let drag = FormDrag.begin(at:visible[0].1,picker:picker,store:store) else { throw RangeError.message("Could not drag the selection.") }
    try require(store.formKeys.count == 2 && drag.faces.count == 2,"Pressing a selected face dropped the rest of the selection.")
    drag.apply(at:CGPoint(x:visible[0].1.x+drag.screenAxis.dx*0.1,y:visible[0].1.y+drag.screenAxis.dy*0.1),to:store)
    try require(store.design.hull.height > start.hull.height && (store.design.hull.form?.crown.front ?? 1) > 1,"A drag did not move every selected face.")
    FormDrag.begin(at:visible[0].1,picker:picker,store:store)?.end(on:store)
    try require(store.formKeys == [visible[0].0],"A plain click on one of several faces did not select it alone.")
    store.formSelection = nil
    try require(store.formGroup.isEmpty,"Clearing the selection left faces selected.")
    return "mirrored splits, moves and seams, multi-face moves, one-sided panels, Shift-click selection"
}

/// Every stock turret shape covers its ring, keeps its panels in order round the ring, mirrors side to side, survives a
/// save, and builds a sound mesh; a newly fitted turret takes the standard shape.
func checkTurretShapes(in directory: URL) throws -> String {
    for shape in TurretShape.allCases {
        for diameter in [1.2,1.6,2.0,2.4] {
            var d = VehicleDesign()
            d.hull.width = 3.4; d.hull.length = 7.2
            try require(d.addCutout(),"No cutout for the turret shape fixture.")
            d.resizeMount(0,to:diameter)
            let ring = d[mount:0].ring, r = ring.diameter/2
            d[mount:0].shell = shape.shell(ringDiameter:ring.diameter)
            let shell = d[mount:0].shell!, owner = FormOwner.turret(0)
            try require(try DesignArchive.decode(DesignArchive.encode(d)) == d,"\(shape.title) did not survive a save.")
            let rings = shell.form?.grid.map { FormGeometry.expanded(d,owner,$0) } ?? FormGeometry.rings(d,owner)
            let centre = V3(Float(ring.position),0,Float(ring.lateral))
            for loop in rings {
                for j in loop.indices {
                    let a = loop[j]-centre, b = loop[(j+1)%loop.count]-centre
                    try require(a.x.isFinite && a.z.isFinite && a.x*b.z-a.z*b.x > 0.0001,"\(shape.title) folds over itself on a \(diameter) m ring.")
                }
            }
            let foot = rings[0].map { SIMD2<Double>(Double($0.x-centre.x),Double($0.z-centre.z)) }
            for j in foot.indices {
                let p = foot[j], q = foot[(j+1)%foot.count], e = q-p
                let reach = abs(p.x*e.y-p.y*e.x)/max(1e-9,(e*e).sum().squareRoot())
                try require(reach >= r+0.049,"\(shape.title) leaves the ring collar showing on a \(diameter) m ring (\(reach) m < \(r+0.052) m).")
            }
            let walls = FormGeometry.faces(d,scope:.closed).filter { $0.key.owner == owner && ![2,4].contains($0.key.band) }
            try require(walls.count >= 4 && walls.allSatisfy { $0.face != nil },"\(shape.title) has unshapeable walls.")
            for f in walls {
                try require(FormGeometry.reflected(f.key,frontToBack:false,in:d).flatMap { FormGeometry.lookup($0,in:walls) } != nil,
                            "\(shape.title) has a panel with no twin across the centreline.")
            }
            if let grid = shell.form?.grid {
                let points = FormGeometry.expanded(d,owner,grid)
                for (i,_) in grid.rows.enumerated() {
                    for (j,u) in grid.columns.enumerated() {
                        let twin = points[i][grid.column(at:PanelGrid.reflection(u,sides:grid.sides,frontToBack:false))!]-centre
                        let p = points[i][j]-centre
                        try require(abs(p.x-twin.x)<0.0005 && abs(p.z+twin.z)<0.0005,"\(shape.title) is not symmetric side to side.")
                    }
                }
            }
            try require(BenchVehicle.body(d).vertices.allSatisfy { $0.position.x.isFinite && $0.normal.x.isFinite && $0.normal.y.isFinite },
                        "\(shape.title) built a broken mesh.")
        }
    }
    let store = WorkshopStore(library:DesignLibrary(directory:directory.appendingPathComponent("Shape checks/Vehicles")))
    store.fit()
    try require(store.currentMount.shell?.name == TurretShape.standard.title && store.currentMount.shell?.form?.grid != nil,
                "A newly fitted turret is not the standard shape.")
    let manager = UndoManager(); manager.groupsByEvent = false
    let fitted = store.design
    manager.beginUndoGrouping(); store.reshapeTurret(.dome,undo:manager); manager.endUndoGrouping()
    try require(store.currentMount.shell?.straightSides == false && store.currentMount.shell?.name == TurretShape.dome.title,"Reshaping did not change the shell.")
    manager.undo()
    try require(store.design == fitted,"Undo did not bring the old shell back.")
    return "\(TurretShape.allCases.count) turret shapes"
}
