import Cocoa
import SwiftUI
import BTDesign

/// Everything the design GUI shows and edits: the open design, what is selected, and which panels are open.
final class WorkshopStore: ObservableObject {
    struct Toast: Equatable { let id = UUID(); let text: String; let warning: Bool }

    @Published var design = VehicleDesign() {
        // A shaft taken out, by removing it, a part at its end, or undo, closes its route editor.
        didSet { if let link=routeLink,!design.powertrain.isConnected(link) {routeLink=nil} }
    }
    /// The design as last saved or opened. Edits since then make the design dirty.
    @Published private(set) var baseline = VehicleDesign()
    @Published private(set) var fileURL: URL?

    @Published private(set) var area = DesignArea.runningGear
    @Published private(set) var component = Component.runningGear
    private var lastComponent: [DesignArea: Component] = [:]

    @Published var category = PartCategory.exterior
    @Published var selectedPart: String?
    @Published var routeLink:ShaftLink? { didSet { routeGuide=nil } }
    @Published var routeGuide:Int?
    @Published var formTool=FormTool.inspect { didSet { formSelection=nil; clearMountSelection(); if formTool != .inspect {routeLink=nil} } }
    /// The face or edge being shaped, the one most recently picked. Clearing it clears the whole selection.
    @Published var formSelection:FormKey? { didSet { if formSelection==nil && !formGroup.isEmpty {formGroup=[]} } }
    /// The other faces or edges picked with Shift or Command, all on the same hull or turret as `formSelection`.
    @Published var formGroup:[FormKey]=[]
    /// Which way shape edits are copied. Left and right match unless the player turns it off.
    @Published var mirror=MirrorAxes.sides
    var formKeys:[FormKey] { formSelection.map {[$0]+formGroup} ?? [] }
    func setFormKeys(_ keys:[FormKey]) {
        guard keys != formKeys else {return}
        formSelection=keys.first; formGroup=Array(keys.dropFirst())
    }
    func deselectForm(_ key:FormKey) { setFormKeys(formKeys.filter {$0 != key}) }
    @Published var cutawayScope=CutawayScope.closed {
        didSet { formSelection=nil;clearMountSelection();if cutawayScope != .hull {routeLink=nil} }
    }
    var cutaway:Bool {
        get {cutawayScope == .hull}
        set {cutawayScope = newValue ? .hull:.closed}
    }
    @Published var snapForm=false
    @Published var partsOpen = true
    @Published var parametersOpen = true
    @Published var libraryOpen = false
    /// The description drops down from the name field.
    @Published var descriptionOpen = false
    @Published private(set) var entries: [DesignLibrary.Entry] = []
    @Published private(set) var toast: Toast?

    @Published private(set) var mountIndex = 0
    @Published private(set) var cutoutSelected = false
    /// A power-train part picked in the cutaway or from its tab. The camera orbits it until it is deselected.
    @Published private(set) var partSelected = false
    @Published private(set) var savedTurrets: [SavedTurret] = []
    let turretLibrary: TurretLibrary
    let library: DesignLibrary
    init(library: DesignLibrary = .standard) {
        self.library = library
        turretLibrary = TurretLibrary(directory:library.directory.deletingLastPathComponent().appendingPathComponent("Turrets"))
        savedTurrets = turretLibrary.entries()
    }
    var currentMount: Turret { design[mount:mountIndex] }
    var parameterDesign: VehicleDesign {
        var d = design
        if area == .turret { d.turret = currentMount }
        return d
    }
    func selectMount(_ index: Int) {
        guard (0..<design.mountCount).contains(index) else { return }
        formSelection=nil; mountIndex=index; select(Component.turretRing); cutoutSelected=true; parametersOpen=true
    }
    var activeFormFace:FormFace? { activeFormFaces.first }
    /// Every selected face or edge, the most recently picked first.
    var activeFormFaces:[FormFace] {
        guard formTool != .inspect,formSelection != nil else {return []}
        let faces=FormGeometry.faces(design,scope:cutawayScope)
        return formKeys.compactMap {FormGeometry.lookup($0,in:faces)}
    }
    private weak var formUndo:UndoManager?
    func recordFormEdit(from before:VehicleDesign,undo:UndoManager?) {
        var contained=design; contained.containEngine()
        if contained != design {design=contained}
        guard before != design,let undo else {return}
        formUndo=undo
        registerShapeChange(from:design,to:before,undo:undo)
    }
    private func registerShapeChange(from newer:VehicleDesign,to older:VehicleDesign,undo:UndoManager) {
        undo.registerUndo(withTarget:self) { [weak undo] store in
            guard let undo,store.design.mountCount==newer.mountCount else {return}
            var d=store.design
            if newer.hull.form != older.hull.form {d.hull.form=older.hull.form}
            if newer.hull.overhang != older.hull.overhang {d.hull.overhang=older.hull.overhang}
            if newer.hull.height != older.hull.height {d.hull.height=older.hull.height}
            for i in 0..<newer.mountCount {
                let a=newer[mount:i], b=older[mount:i]
                if a.shell?.form != b.shell?.form {d[mount:i].shell?.form=b.shell?.form}
                if a.shell?.straightSides != b.shell?.straightSides {d[mount:i].shell?.straightSides=b.shell?.straightSides}
                if a.shell?.height != b.shell?.height, let h=b.shell?.height {d[mount:i].shell?.height=h}
                if a.shell?.bustle != b.shell?.bustle, let t=b.shell?.bustle {d[mount:i].shell?.bustle=t}
                if a.shell?.name != b.shell?.name, let n=b.shell?.name {d[mount:i].shell?.name=n}
                if a.ring.center != b.ring.center {d[mount:i].ring.center=b.ring.center}
                if a.ring.diameter != b.ring.diameter {d[mount:i].ring.diameter=b.ring.diameter}
            }
            guard d.containMounts() else {return}
            d.containEngine()
            let prior=store.design
            store.formSelection=nil;store.design=d
            store.registerShapeChange(from:d,to:prior,undo:undo)
        }
        undo.setActionName("Shape edit")
    }
    /// Picks a face or edge. `adding` keeps the rest of the selection when it is on the same hull or turret.
    func selectForm(_ face:FormFace,adding:Bool=false) {
        let kept=adding ? formKeys.filter {$0.owner==face.key.owner && $0 != face.key}:[]
        switch face.key.owner {
        case .hull:
            let plate:Component
            switch face.name {
            case "Roof":plate = .roof
            case "Lower glacis":plate = .lowerGlacis
            case "Upper glacis":plate = .upperGlacis
            case "Rear":plate = .rear
            default:plate = .sides
            }
            let shelf=face.name=="Shelf" || (face.key.band==1 && [0,2].contains(face.key.side))
            select(shelf ? .sponsons:plate)
        case .turret(let i):selectMount(i)
        }
        formSelection=face.key; formGroup=kept; cutoutSelected=false; parametersOpen=true
    }
    func clearMountSelection() { cutoutSelected=false }
    func addCutout() {
        var d=design
        guard d.addCutout() else { show("No room for another cutout",warning:true); return }
        design=d; selectMount(d.mountCount-1)
    }
    func removeCutout() {
        guard design.mountCount>0 else { return }
        formUndo?.removeAllActions(withTarget:self)
        var d=design
        if case .turret(let i)=cutawayScope {
            if i==mountIndex {cutawayScope = .closed}
            else if i>mountIndex {cutawayScope = .turret(i-1)}
        }
        if d.mountCount==1 {d.turret=Turret();d.hasPrimaryMount=false}
        else if mountIndex==0 {d.turret=d.additionalTurrets.removeFirst()}
        else {d.additionalTurrets.remove(at:mountIndex-1)}
        mountIndex=max(0,min(mountIndex,d.mountCount-1)); design=d;clearMountSelection();formSelection=nil;selectMount(mountIndex)
    }
    /// Fits a saved assembly, or a fresh shell of the given shape, to the selected cutout, adding one if there is none.
    func fit(_ assembly: Turret? = nil,shape: TurretShape = .standard) {
        formUndo?.removeAllActions(withTarget:self)
        if design.mountCount==0 {addCutout();guard design.mountCount>0 else {return}}
        let ring=currentMount.ring
        var fitted=assembly ?? currentMount
        if assembly == nil || fitted.shell == nil { fitted.shell=shape.shell(ringDiameter:ring.diameter) }
        fitted.ring.center=ring.center; fitted.ring.diameter=ring.diameter
        design[mount:mountIndex]=fitted; selectMount(mountIndex)
    }
    /// Replaces the selected turret's shell with a stock shape, keeping its ring and basket. Undo restores the old shell.
    func reshapeTurret(_ shape: TurretShape,undo: UndoManager?) {
        guard design.mountCount>0,var shell=currentMount.shell else {return}
        let before=design, fresh=shape.shell(ringDiameter:currentMount.ring.diameter)
        if shell.name=="Turret" || TurretShape.allCases.contains(where:{$0.title==shell.name}) {shell.name=fresh.name}
        shell.form=fresh.form; shell.straightSides=fresh.straightSides; shell.height=fresh.height; shell.bustle=fresh.bustle
        formSelection=nil
        design[mount:mountIndex].shell=shell
        recordFormEdit(from:before,undo:undo)
    }
    func saveTurret(named name: String) {
        let trimmed=name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !trimmed.isEmpty, currentMount.shell != nil else { return }
        var turret=currentMount; turret.shell?.name=trimmed; turret.ring.center = .zero
        do {
            try turretLibrary.save(SavedTurret(name:trimmed,assembly:turret))
            savedTurrets=turretLibrary.entries(); category = .turrets
            show("Saved “"+trimmed+"”")
        } catch {show(error.localizedDescription,warning:true)}
    }

    var isDirty: Bool { design != baseline }

    // MARK: Selection

    func select(_ area: DesignArea) {
        routeLink=nil
        formSelection=nil
        cutoutSelected = area == .turret && design.mountCount>0
        self.area = area
        component = lastComponent[area] ?? area.components[0]
        partSelected = EngineTool.train.contains(component)
        revealEngine()
    }
    func select(_ component: Component) {
        routeLink=nil
        formSelection=nil
        cutoutSelected = component.area == .turret && design.mountCount>0
        area = component.area; self.component = component; lastComponent[component.area] = component
        partSelected = EngineTool.train.contains(component)
        revealEngine()
    }
    /// The power train sits inside the hull, so choosing any part of it lifts the roof off to show it.
    private func revealEngine() {
        if EngineTool.train.contains(component) && !cutaway { cutaway = true }
    }
    /// Picks a part of the power train, as clicking it in the cutaway does.
    func selectTrain(_ part: Component) { select(part); parametersOpen = true }
    /// Clicking empty space or pressing Escape: the cutout or part is no longer selected and the camera recentres. The
    /// parameters stay on the same page.
    func deselect() { cutoutSelected = false; partSelected = false }
    /// What the camera orbits: a fitted power-train part, or the selected cutout.
    var focusedPart: Component? { partSelected && EngineTool.train.contains(component) ? component : nil }
    var focusedMount: Int? { cutoutSelected && area == .turret ? mountIndex : nil }
    /// Moves the engine as the cutaway drag does: snapping to the floor's centroid and centreline unless `snap` is zero.
    @discardableResult
    func moveEngine(to point: SIMD2<Double>,snap: Double) -> (centroid: Bool, centreline: Bool) {
        var d = design
        let snapped = d.moveEngine(to:point,snap:snap)
        if d != design { design = d }
        return snapped
    }
    func selectPart(_ id: String) { selectedPart = selectedPart == id ? nil : id }

    // MARK: Editing

    func value(_ p: Parameter) -> Double { p.value(in:parameterDesign) }
    func set(_ p: Parameter,_ v: Double) {
        var d = design
        if area == .turret {
            guard design.mountCount>0 else {return}
            var proxy=parameterDesign; p.set(v,in:&proxy)
            if p.id=="turret.ring" {d.resizeMount(mountIndex,to:proxy.turret.ring.diameter)}
            else if p.id=="turret.position" || p.id=="turret.lateral" {d.moveMount(mountIndex,to:proxy.turret.ring.center)}
            else {d[mount:mountIndex]=proxy.turret}
        } else {
            p.set(v,in:&d)
            if d.hull != design.hull && !d.containMounts() { return }
            if d.powertrain.engine != design.powertrain.engine || d.hull != design.hull || d.runningGear != design.runningGear {
                d.containEngine()
            }
        }
        if d != design { design = d }
    }

    /// Replaces the engine with a template's, where the old one stands. Undo brings the old engine back.
    func applyTemplate(_ t: EngineTemplate,undo: UndoManager?) {
        let before = design.powertrain.engine
        var d = design
        d.powertrain.engine = t.engine(at:before)
        d.containEngine()
        guard d != design else { return }
        design = d
        recordEngineChange(from:before,"Engine: "+t.title,undo:undo)
    }
    private func recordEngineChange(from before: Engine,_ name: String,undo: UndoManager?) {
        guard let undo,before != design.powertrain.engine else { return }
        formUndo = undo
        let after = design.powertrain.engine
        undo.registerUndo(withTarget:self) { [weak undo] store in
            var d = store.design
            d.powertrain.engine = before
            d.containEngine()
            store.design = d
            store.recordEngineChange(from:after,name,undo:undo)
        }
        undo.setActionName(name)
    }

    // MARK: Files

    func save() {
        var d = design
        d.name = d.name.trimmingCharacters(in:.whitespacesAndNewlines)
        if d.name.isEmpty { d.name = "Untitled design" }
        let target = library.url(for:d)
        if FileManager.default.fileExists(atPath:target.path), target.standardizedFileURL != fileURL?.standardizedFileURL {
            guard ask("Replace “\(d.name)”?","A saved design already has this name. Replacing it can’t be undone.",["Replace","Cancel"]) == 0 else { return }
        }
        do {
            let url = try library.save(d)
            design = d; baseline = d; fileURL = url
            show("Saved “\(d.name)”")
        } catch { show("Couldn’t save: \(error.localizedDescription)",warning:true) }
    }

    func newDesign() {
        guard resolveUnsaved(before:"starting a new design") else { return }
        formUndo?.removeAllActions(withTarget:self)
        cutawayScope = .closed;formSelection=nil; mountIndex=0; cutoutSelected=false
        design = VehicleDesign(); baseline = design; fileURL = nil
        selectedPart = nil
        select(DesignArea.runningGear)
        show("New design")
    }

    func openLibrary() { entries = library.entries(); libraryOpen = true; descriptionOpen = false }

    /// Takes the design to the testing ground. The testing ground isn't built yet, so this does nothing for now.
    func enterTestingGround() {}

    func open(_ entry: DesignLibrary.Entry) {
        guard entry.url.standardizedFileURL != fileURL?.standardizedFileURL || isDirty else { libraryOpen = false; return }
        guard resolveUnsaved(before:"opening “\(entry.name)”") else { return }
        do {
            var d = try library.load(entry.url)
            guard d.containMounts() else {show("Cutouts do not fit this deck",warning:true);return}
            d.containEngine()
            formUndo?.removeAllActions(withTarget:self)
            cutawayScope = .closed;formSelection=nil; mountIndex=0; cutoutSelected=false
            routeLink=nil
            design = d; baseline = d; fileURL = entry.url
            libraryOpen = false
            show("Opened “\(d.name)”")
        } catch { show("Couldn’t open “\(entry.name)”: \(error.localizedDescription)",warning:true) }
    }

    func trash(_ entry: DesignLibrary.Entry) {
        guard ask("Move “\(entry.name)” to the Trash?","You can put it back from the Trash in Finder.",["Move to Trash","Cancel"]) == 0 else { return }
        do {
            try library.delete(entry)
            if entry.url.standardizedFileURL == fileURL?.standardizedFileURL { fileURL = nil; baseline = VehicleDesign(name:"") }
            entries = library.entries()
        } catch { show("Couldn’t move it to the Trash: \(error.localizedDescription)",warning:true) }
    }

    /// Offers to save unsaved changes. Returns false if the person cancels.
    func resolveUnsaved(before action: String) -> Bool {
        guard isDirty else { return true }
        switch ask("Save changes to “\(design.name)” before \(action)?","Your changes will be lost if you don’t save them.",["Save","Don’t Save","Cancel"]) {
        case 0: save(); return !isDirty
        case 1: return true
        default: return false
        }
    }

    func show(_ text: String,warning: Bool = false) {
        let t = Toast(text:text,warning:warning)
        withAnimation(.easeOut(duration:0.18)) { toast = t }
        DispatchQueue.main.asyncAfter(deadline:.now()+2.6) { [weak self] in
            guard self?.toast == t else { return }
            withAnimation(.easeIn(duration:0.3)) { self?.toast = nil }
        }
    }

    /// A standard alert. Returns the index of the chosen button.
    private func ask(_ message: String,_ info: String,_ buttons: [String]) -> Int {
        let alert = NSAlert()
        alert.messageText = message; alert.informativeText = info
        for b in buttons { alert.addButton(withTitle:b) }
        let response = alert.runModal()
        return response.rawValue-NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
    }
}

extension WorkshopStore {
    /// Opens the route editor on a shaft the player has run, the side shafts first from the steering or the final drives.
    func editShaftRoutes(_ link:ShaftLink?=nil) {
        let order:[ShaftLink]=component == .steering || component == .finalDrive ? [.left,.right,.propeller]:[.propeller,.left,.right]
        guard let chosen=link ?? order.first(where:design.powertrain.isConnected),design.powertrain.isConnected(chosen) else {return}
        formTool = .inspect
        if !cutaway {cutaway=true}
        routeLink=chosen
    }

    // MARK: Fitting the train

    /// What fitting, removing and connecting change, so undo restores exactly that and leaves the part settings alone.
    struct TrainState: Equatable {
        var fitted:Set<Component>, shafts:Set<ShaftLink>, routing:ShaftRouting?, engine:SIMD2<Double>
    }
    var trainState:TrainState {
        let p=design.powertrain
        return TrainState(fitted:p.fitted,shafts:p.shafts,routing:p.shaftRouting,engine:SIMD2(p.engine.position,p.engine.lateral))
    }
    private func apply(_ state:TrainState) {
        var d=design
        d.powertrain.fitted=state.fitted;d.powertrain.shafts=state.shafts;d.powertrain.shaftRouting=state.routing
        d.powertrain.engine.position=state.engine.x;d.powertrain.engine.lateral=state.engine.y
        if d != design {design=d}
    }
    private func recordTrainEdit(from before:TrainState,_ name:String,undo:UndoManager?) {
        guard let undo,before != trainState else {return}
        formUndo=undo
        let after=trainState
        undo.registerUndo(withTarget:self) { [weak undo] store in
            store.apply(before)
            store.recordTrainEdit(from:after,name,undo:undo)
        }
        undo.setActionName(name)
    }
    /// Puts a part in the hull, in the place the layout keeps for it. The engine stays clear of whatever else is fitted.
    func fitPart(_ part:Component,undo:UndoManager?) {
        guard Component.train.contains(part),!design.powertrain.isFitted(part) else {return}
        let before=trainState
        var d=design;d.powertrain.fit(part);d.containEngine();design=d
        recordTrainEdit(from:before,"Fit "+part.title.lowercased(),undo:undo)
    }
    /// Takes a part out of the hull with every shaft to it.
    func removePart(_ part:Component,undo:UndoManager?) {
        guard design.powertrain.isFitted(part) else {return}
        let before=trainState
        var d=design;d.powertrain.remove(part);design=d
        recordTrainEdit(from:before,"Remove "+part.title.lowercased(),undo:undo)
    }
    /// Runs a straight shaft between two fitted flanges.
    func connect(_ link:ShaftLink,undo:UndoManager?) {
        let p=design.powertrain
        guard !p.isConnected(link) else {return}
        guard p.canConnect(link) else {
            let missing=[link.from,link.to].filter{!p.isFitted($0)}.map{$0.title.lowercased()}
            show("Fit the "+missing.joined(separator:" and the ")+" first",warning:true);return
        }
        let before=trainState
        var d=design;d.powertrain.connect(link);design=d
        recordTrainEdit(from:before,"Add shaft",undo:undo)
        show("Shaft run from the \(link.fromTitle) to the \(link.toTitle)")
    }
    func disconnect(_ link:ShaftLink,undo:UndoManager?) {
        guard design.powertrain.shafts.contains(link) else {return}
        let before=trainState
        var d=design;d.powertrain.disconnect(link);design=d
        recordTrainEdit(from:before,"Remove shaft",undo:undo)
    }

    func setRouting(_ value:ShaftRouting) {
        let stored:ShaftRouting? = value == ShaftRouting() ? nil:value
        if design.powertrain.shaftRouting != stored {design.powertrain.shaftRouting=stored}
    }

    func changeSetback(_ distance:Double) {
        var routing=design.powertrain.shaftRouting ?? ShaftRouting()
        let limit=design.drivetrainLayout.maximumSetback
        routing.setback=distance>=0.45 && limit>=0.45 ? min(distance,limit):0
        setRouting(routing)
        routeGuide=nil
    }

    func addShaftJoint() {
        guard let link=routeLink,let insertion=design.drivetrainLayout.shaft(link).inserted() else {return}
        var routing=design.powertrain.shaftRouting ?? ShaftRouting()
        routing[link]=insertion.guides;setRouting(routing);routeGuide=insertion.index
    }

    func removeShaftJoint(all:Bool=false) {
        guard let link=routeLink else {return}
        var routing=design.powertrain.shaftRouting ?? ShaftRouting()
        var guides=design.drivetrainLayout.shaft(link).guides
        if all {guides=[]}
        else if let i=routeGuide,guides.indices.contains(i) {guides.remove(at:i)}
        else {return}
        routing[link]=guides;setRouting(routing);routeGuide=nil
    }

    func moveShaftJoint(_ index:Int,to point:SIMD3<Double>) {
        guard let link=routeLink,let guides=design.drivetrainLayout.shaft(link).moving(index,to:point) else {return}
        var routing=design.powertrain.shaftRouting ?? ShaftRouting()
        routing[link]=guides
        var draft=design;draft.powertrain.shaftRouting=routing
        routing[link]=draft.drivetrainLayout.shaft(link).guides
        setRouting(routing)
    }

    func recordRouteEdit(from before:ShaftRouting?,undo:UndoManager?) {
        guard let undo,before != design.powertrain.shaftRouting else {return}
        formUndo=undo
        undo.registerUndo(withTarget:self) { [weak undo] store in
            let current=store.design.powertrain.shaftRouting
            store.design.powertrain.shaftRouting=before;store.routeGuide=nil
            store.recordRouteEdit(from:current,undo:undo)
        }
        undo.setActionName("Edit shaft route")
    }
}
