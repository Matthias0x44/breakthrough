import SwiftUI
import BTDesign

struct FormToolbar:View {
    @ObservedObject var store:WorkshopStore
    var body:some View {
        HStack(spacing:2) {
            tool("cursorarrow","Select parts and cutouts",store.formTool == .inspect) {store.formTool = .inspect}
            tool("square.fill","Shape faces",store.formTool == .face) {store.formTool = .face}
            tool("line.diagonal","Shape edges",store.formTool == .edge) {store.formTool = .edge}
            Divider().frame(height:18)
            tool("square.3.layers.3d","Toggle hull cutaway",store.cutawayScope != .closed) {
                store.cutawayScope = store.cutawayScope == .closed ? .hull:.closed
            }
            if (0..<store.design.mountCount).contains(where:{store.design[mount:$0].shell != nil}) {
                Menu {
                    Button("Exterior") {store.cutawayScope = .closed}
                    Button("Hull interior") {store.cutawayScope = .hull}
                    ForEach(0..<store.design.mountCount,id:\.self) { i in
                        if store.design[mount:i].shell != nil {
                            Button("Turret \(i+1) interior") {store.cutawayScope = .turret(i);store.selectMount(i)}
                        }
                    }
                } label:{Image(systemName:"chevron.down")}
                .menuStyle(.borderlessButton).fixedSize().help("Choose cutaway assembly")
                .accessibilityLabel("Choose cutaway assembly")
            }
            if store.formTool != .inspect {
                tool("grid","Snap shape edits to 5 cm",store.snapForm) {store.snapForm.toggle()}
                Divider().frame(height:18)
                mirror(.mirrorSides,"Mirror side to side: an edit on one side is copied to the other",.sides)
                mirror(.mirrorEnds,"Mirror front to back: an edit at one end is copied to the other",.ends)
            }
        }.padding(4).panelBackground()
    }
    private func mirror(_ glyph:Glyph,_ label:String,_ axis:MirrorAxes)->some View {
        let active=store.mirror.contains(axis)
        return Button {
            if active {store.mirror.remove(axis)} else {store.mirror.insert(axis)}
        } label:{
            GlyphView(glyph:glyph,color:active ? Theme.accent:Theme.text,lineWidth:1.4)
                .frame(width:19,height:19).frame(width:29,height:27)
                .background(RoundedRectangle(cornerRadius:5).fill(active ? Theme.accent.opacity(0.17):Color.clear))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(label).accessibilityLabel(label).accessibilityValue(active ? "On":"Off")
    }
    private func tool(_ icon:String,_ label:String,_ active:Bool,_ action:@escaping ()->Void)->some View {
        Button(action:action) {
            Image(systemName:icon).font(.system(size:13,weight:.semibold))
                .foregroundColor(active ? Theme.accent:Theme.text)
                .frame(width:29,height:27)
                .background(RoundedRectangle(cornerRadius:5).fill(active ? Theme.accent.opacity(0.17):Color.clear))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(label).accessibilityLabel(label).accessibilityValue(active ? "On":"Off")
    }
}

struct FormAdjustment:View {
    /// The selected faces or edges, the most recently picked first.
    let faces:[FormFace]
    @ObservedObject var store:WorkshopStore
    @Environment(\.undoManager) var undo
    var body:some View {
        let edges=faces[0].key.edge != nil, noun=edges ? "edge":"face"
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Text(faces.count==1 ? "Move "+noun:"Move \(faces.count) \(noun)s")
                Spacer()
                Button("−5 cm") {step(-0.05)}
                Button("+5 cm") {step(0.05)}
            }
            if faces.allSatisfy({$0.key.edge==nil && [0,1].contains($0.key.band)}) {
                HStack {
                    Text(faces.count==1 ? "Split face":"Split faces")
                    Spacer()
                    Button("Vertical") {split(.vertical)}
                    Button("Horizontal") {split(.horizontal)}
                }
            }
            if let merged=FormGeometry.merging(store.design,faces.map(\.key),mirror:store.mirror) {
                Button(faces.count==1 ? "Dissolve seam":"Dissolve seams") {
                    let before=store.design;store.formSelection=nil;store.design=merged
                    store.recordFormEdit(from:before,undo:undo ?? NSApp.keyWindow?.undoManager)
                }
            }
            Text(hint(noun)).font(.system(size:11)).foregroundColor(Theme.tertiary).fixedSize(horizontal:false,vertical:true)
        }.font(.system(size:12))
    }
    private func hint(_ noun:String)->String {
        let mirrored:String
        switch store.mirror {
        case [.sides,.ends]:mirrored="Mirrored side to side and front to back."
        case .sides:mirrored="Mirrored side to side."
        case .ends:mirrored="Mirrored front to back."
        default:mirrored="Not mirrored."
        }
        return mirrored+" Shift-click to add or remove a "+noun+"."
    }
    private func split(_ direction:SplitDirection) {
        let before=store.design
        let edit=FormGeometry.split(before,faces:faces,direction:direction,mirror:store.mirror)
        guard edit.design != before else {store.show(faces.count==1 ? "Section is at its split limit":"A section is at its split limit",warning:true);return}
        // Keep each face's first half selected as the immediate drag or nudge target.
        store.design=edit.design
        if let keys=edit.keys {store.setFormKeys(keys)}
        store.recordFormEdit(from:before,undo:undo ?? NSApp.keyWindow?.undoManager)
    }
    private func step(_ amount:Double) {
        let before=store.design
        let edit=FormGeometry.edited(before,faces:faces,by:amount,mirror:store.mirror)
        store.design=edit.design
        if let keys=edit.keys {store.setFormKeys(keys)}
        store.recordFormEdit(from:before,undo:undo ?? NSApp.keyWindow?.undoManager)
    }
}
