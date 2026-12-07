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
            tool("square.3.layers.3d","Hull roof cutaway",store.cutaway) {store.cutaway.toggle()}
            if store.formTool != .inspect {
                tool("grid","Snap shape edits to 5 cm",store.snapForm) {store.snapForm.toggle()}
            }
        }.padding(4).panelBackground()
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
    let face:FormFace
    @ObservedObject var store:WorkshopStore
    @Environment(\.undoManager) var undo
    var body:some View {
        HStack {
            Text(face.key.edge == nil ? "Move face":"Move edge")
            Spacer()
            Button("−5 cm") {step(-0.05)}
            Button("+5 cm") {step(0.05)}
        }.font(.system(size:12))
    }
    private func step(_ amount:Double) {
        let before=store.design
        store.design=FormGeometry.edited(before,face:face,by:amount)
        store.recordFormEdit(from:before,undo:undo ?? NSApp.keyWindow?.undoManager)
    }
}
