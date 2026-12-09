import SwiftUI
import BTDesign

struct TurretTools: View {
    @ObservedObject var store: WorkshopStore
    @Environment(\.undoManager) var undo
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            if store.design.mountCount==0 {
                Button("Add cutout") {store.addCutout()}
                Button("Fit default turret") {store.fit()}
            } else {
                HStack {
                    Picker("Cutout",selection:Binding(get:{store.mountIndex},set:{store.selectMount($0)})) {
                        ForEach(0..<store.design.mountCount,id:\.self) { Text("Cutout \($0+1)").tag($0) }
                    }.labelsHidden()
                    Button { store.addCutout() } label:{Image(systemName:"plus")}.help("Add cutout")
                    Button {store.removeCutout()} label:{Image(systemName:"minus")}.help("Remove selected cutout")
                }
                if let shell=store.currentMount.shell {
                    HStack {
                        Text(shell.name).lineLimit(1); Spacer()
                        Button {
                            if store.cutawayScope == .turret(store.mountIndex) {store.cutawayScope = .closed}
                            store.formSelection=nil
                            store.design[mount:store.mountIndex].shell=nil
                        } label:{Image(systemName:"xmark")}.help("Lift turret off cutout")
                    }
                    Menu {
                        ForEach(TurretShape.allCases,id:\.self) { shape in
                            Button(shape.title) { store.reshapeTurret(shape,undo:undo ?? NSApp.keyWindow?.undoManager) }
                        }
                    } label: {
                        HStack(spacing:6) {
                            Image(systemName:"square.stack.3d.up").font(.system(size:11,weight:.semibold))
                            Text("Start from a shape").font(.system(size:12,weight:.semibold))
                            Spacer(minLength:4)
                            Image(systemName:"chevron.down").font(.system(size:9,weight:.bold))
                        }
                        .foregroundColor(Theme.text).padding(.horizontal,10).frame(height:28)
                        .background(RoundedRectangle(cornerRadius:7,style:.continuous).fill(Theme.well))
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden)
                    .help("Replace this shell with a stock shape. Its ring and basket stay; Command-Z restores the old shell.")
                    shellSlider("Height",\.height,0.35...1.4)
                    shellSlider("Bustle",\.bustle,0...0.7)
                } else {
                    Button("Fit default turret") {store.fit()}
                }
            }
        }.font(.system(size:12)).foregroundColor(Theme.text)
    }
    private func shellSlider(_ label:String,_ path:WritableKeyPath<TurretShell,Double>,_ range:ClosedRange<Double>) -> some View {
        let value=Binding<Double>(get:{store.currentMount.shell?[keyPath:path] ?? range.lowerBound},
                                  set:{store.design[mount:store.mountIndex].shell?[keyPath:path]=$0})
        return HStack { Text(label); Slider(value:value,in:range,step:0.01); Text(String(format:"%.2f m",value.wrappedValue)).monospacedDigit() }
    }
}

struct TurretShelf: View {
    @ObservedObject var store: WorkshopStore
    @State private var naming=false
    @State private var name=""
    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            Button("Save fitted assembly…") {
                name=store.currentMount.shell?.name ?? ""; naming=true
            }.disabled(store.currentMount.shell == nil)
            if naming {
                TextField("Assembly name",text:$name).onSubmit { save() }
                HStack {Button("Save",action:save); Button("Cancel"){naming=false}}
            }
            SectionLabel("Standard shapes")
            ForEach(TurretShape.allCases,id:\.self) { shape in
                Button {store.fit(shape:shape)} label:{
                    HStack(spacing:8) {
                        GlyphView(glyph:Glyph.turretShape(shape),color:Theme.text).frame(width:22,height:22)
                        Text(shape.title); Spacer()
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help(shape.summary+" Fits to cutout \(store.mountIndex+1).")
            }
            if !store.savedTurrets.isEmpty { SectionLabel("Saved assemblies").padding(.top,4) }
            ForEach(store.savedTurrets) { entry in
                Button {store.fit(entry.assembly)} label:{
                    HStack {Image(systemName:"square.stack.3d.up");Text(entry.name);Spacer()}
                }.help("Fit to cutout \(store.mountIndex+1)")
            }
        }.frame(maxWidth:.infinity,alignment:.leading).font(.system(size:12))
    }
    private func save() {
        guard !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {return}
        store.saveTurret(named:name); naming=false
    }
}
