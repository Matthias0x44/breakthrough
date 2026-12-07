import SwiftUI
import BTDesign

struct TurretTools: View {
    @ObservedObject var store: WorkshopStore
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Picker("Cutout",selection:Binding(get:{store.mountIndex},set:{store.selectMount($0)})) {
                    ForEach(0..<store.design.mountCount,id:\.self) { Text("Cutout \($0+1)").tag($0) }
                }.labelsHidden()
                Button { store.addCutout() } label:{Image(systemName:"plus")}.help("Add cutout")
                if store.design.mountCount>1 {
                    Button {store.removeCutout()} label:{Image(systemName:"minus")}.help("Remove selected cutout")
                }
            }
            if let shell=store.currentMount.shell {
                HStack {
                    Text(shell.name).lineLimit(1); Spacer()
                    Button { store.design[mount:store.mountIndex].shell=nil } label:{Image(systemName:"xmark")}.help("Lift turret off cutout")
                }
                shellSlider("Height",\.height,0.35...1.4)
                shellSlider("Bustle",\.bustle,0...0.7)
            } else {
                Button("Fit default turret") {store.fit()}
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
            Button("Default turret") {store.fit()}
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
