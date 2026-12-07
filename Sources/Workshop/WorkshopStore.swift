import Cocoa
import SwiftUI
import BTDesign

/// Everything the design GUI shows and edits: the open design, what is selected, and which panels are open.
final class WorkshopStore: ObservableObject {
    struct Toast: Equatable { let id = UUID(); let text: String; let warning: Bool }

    @Published var design = VehicleDesign()
    /// The design as last saved or opened. Edits since then make the design dirty.
    @Published private(set) var baseline = VehicleDesign()
    @Published private(set) var fileURL: URL?

    @Published private(set) var area = DesignArea.runningGear
    @Published private(set) var component = Component.runningGear
    private var lastComponent: [DesignArea: Component] = [:]

    @Published var category = PartCategory.exterior
    @Published var selectedPart: String?
    @Published var formTool=FormTool.inspect { didSet { formSelection=nil; clearMountSelection() } }
    @Published var formSelection:FormKey?
    @Published var cutaway=false {didSet { formSelection=nil; clearMountSelection() }}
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
    var activeFormFace:FormFace? {
        guard formTool != .inspect,let key=formSelection,
              var f=FormGeometry.faces(design,cutaway:cutaway).first(where:{$0.key.owner==key.owner && $0.key.band==key.band && $0.key.side==key.side}) else {return nil}
        f.key.edge=key.edge
        return f
    }
    private weak var formUndo:UndoManager?
    func recordFormEdit(from before:VehicleDesign,undo:UndoManager?) {
        guard before != design,let undo else {return}
        formUndo=undo
        registerShapeChange(from:design,to:before,undo:undo)
    }
    private func registerShapeChange(from newer:VehicleDesign,to older:VehicleDesign,undo:UndoManager) {
        undo.registerUndo(withTarget:self) { [weak undo] store in
            guard let undo,store.design.mountCount==newer.mountCount else {return}
            var d=store.design
            if newer.hull.form != older.hull.form {d.hull.form=older.hull.form}
            if newer.hull.height != older.hull.height {d.hull.height=older.hull.height}
            for i in 0..<newer.mountCount {
                let a=newer[mount:i], b=older[mount:i]
                if a.shell?.form != b.shell?.form {d[mount:i].shell?.form=b.shell?.form}
                if a.shell?.height != b.shell?.height, let h=b.shell?.height {d[mount:i].shell?.height=h}
                if a.ring.center != b.ring.center {d[mount:i].ring.center=b.ring.center}
                if a.ring.diameter != b.ring.diameter {d[mount:i].ring.diameter=b.ring.diameter}
            }
            guard d.containMounts() else {return}
            let prior=store.design
            store.design=d
            store.registerShapeChange(from:d,to:prior,undo:undo)
        }
        undo.setActionName("Shape edit")
    }
    func selectForm(_ face:FormFace) {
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
            select(plate)
        case .turret(let i):selectMount(i)
        }
        formSelection=face.key; cutoutSelected=false; parametersOpen=true
    }
    func clearMountSelection() { cutoutSelected=false }
    func addCutout() {
        var d=design
        guard d.addCutout() else { show("No room for another cutout",warning:true); return }
        design=d; selectMount(d.mountCount-1)
    }
    func removeCutout() {
        guard design.mountCount>1 else { return }
        formUndo?.removeAllActions(withTarget:self)
        var d=design
        if mountIndex==0 {d.turret=d.additionalTurrets.removeFirst()}
        else {d.additionalTurrets.remove(at:mountIndex-1)}
        mountIndex=min(mountIndex,d.mountCount-1); design=d; selectMount(mountIndex)
    }
    func fit(_ assembly: Turret? = nil) {
        formUndo?.removeAllActions(withTarget:self)
        let ring=currentMount.ring
        var fitted=assembly ?? currentMount
        if assembly == nil || fitted.shell == nil { fitted.shell=TurretShell() }
        fitted.ring.center=ring.center; fitted.ring.diameter=ring.diameter
        design[mount:mountIndex]=fitted; selectMount(mountIndex)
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
        formSelection=nil
        cutoutSelected = area == .turret
        self.area = area
        component = lastComponent[area] ?? area.components[0]
    }
    func select(_ component: Component) {
        formSelection=nil
        cutoutSelected = component.area == .turret
        area = component.area; self.component = component; lastComponent[component.area] = component
    }
    func selectPart(_ id: String) { selectedPart = selectedPart == id ? nil : id }

    // MARK: Editing

    func value(_ p: Parameter) -> Double { p.value(in:parameterDesign) }
    func set(_ p: Parameter,_ v: Double) {
        var d = design
        if area == .turret {
            var proxy=parameterDesign; p.set(v,in:&proxy)
            if p.id=="turret.ring" {d.resizeMount(mountIndex,to:proxy.turret.ring.diameter)}
            else if p.id=="turret.position" || p.id=="turret.lateral" {d.moveMount(mountIndex,to:proxy.turret.ring.center)}
            else {d[mount:mountIndex]=proxy.turret}
        } else {
            p.set(v,in:&d)
            if d.hull != design.hull && !d.containMounts() { return }
        }
        if d != design { design = d }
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
        formSelection=nil; mountIndex=0; cutoutSelected=false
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
            formUndo?.removeAllActions(withTarget:self)
        formSelection=nil; mountIndex=0; cutoutSelected=false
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
