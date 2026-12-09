import SwiftUI
import BTDesign

struct ShaftRoutePanel: View {
    @ObservedObject var store:WorkshopStore
    @Environment(\.undoManager) private var undo

    private func edit(_ action:()->Void) {
        let before=store.design.powertrain.shaftRouting
        action()
        store.recordRouteEdit(from:before,undo:undo ?? NSApp.keyWindow?.undoManager)
    }

    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            if let link=store.routeLink,store.design.powertrain.isConnected(link) {
                let layout=store.design.drivetrainLayout
                let run=layout.shaft(link)
                HStack {
                    SectionLabel("Shaft routing")
                    Spacer()
                    Button("Done"){store.routeLink=nil}
                }
                Picker("Connection",selection:Binding(get:{link},set:{store.routeLink=$0})) {
                    ForEach(ShaftLink.allCases.filter(store.design.powertrain.isConnected),id:\.self){ Text($0.title).tag($0) }
                }.labelsHidden()
                if link != .propeller {
                    if layout.setback==0 {
                        Text("Direct coupling").foregroundColor(Theme.secondary)
                        Button("Fit side shafts"){edit{store.changeSetback(0.70)}}
                            .disabled(layout.maximumSetback<0.45)
                        if layout.maximumSetback<0.45 {
                            Text("Insufficient room to move the transmission inboard.")
                            if layout.routing.setback>0 {Button("Restore direct couplings"){edit{store.changeSetback(0)}}}
                        }
                    } else {
                        adjustment("Transmission setback",layout.setback,canLess:layout.setback>0.451,canMore:layout.setback<layout.maximumSetback-0.001) { sign in
                            edit{store.changeSetback(max(0.45,layout.setback+sign*0.1))}
                        }
                        Button("Restore direct couplings"){edit{store.changeSetback(0)}}
                    }
                }
                if run.enabled {
                    Text(String(format:"%.2f m   ·   %.1f° max joint angle",run.length,run.jointAngle))
                        .monospacedDigit().foregroundColor(Theme.secondary)
                    if let warning=store.design.shaftInterference(link,layout:layout) {Text(warning).foregroundColor(.orange)}
                    HStack {
                        Button("Add joint"){edit{store.addShaftJoint()}}.disabled(run.largestSpan==nil)
                        Button("Remove"){edit{store.removeShaftJoint()}}.disabled(store.routeGuide.map{!run.guides.indices.contains($0)} ?? true)
                        Button("Straighten"){edit{store.removeShaftJoint(all:true)}}.disabled(run.guides.isEmpty)
                    }
                    if !run.guides.isEmpty {
                        HStack {
                            ForEach(run.guides.indices,id:\.self) { i in
                                Button("J\(i+1)"){store.routeGuide=i}
                                    .foregroundColor(store.routeGuide==i ? .accentColor:Theme.secondary)
                            }
                        }
                        if let i=store.routeGuide,run.guides.indices.contains(i) {
                            let joint=run.points[i+1]
                            adjustment("Height above floor",joint.y-layout.interior.floorHeight){step in
                                edit{store.moveShaftJoint(i,to:joint+SIMD3(0,step*0.05,0))}
                            }
                            Text("Drag the joint in the cutaway to move it along or across the hull.").foregroundColor(Theme.secondary)
                        }
                    }
                }
            } else {
                ShaftList(store:store)
            }
        }.controlSize(.small).font(.system(size:11)).frame(maxWidth:.infinity,alignment:.leading)
    }

    private func adjustment(_ label:String,_ value:Double,canLess:Bool=true,canMore:Bool=true,action:@escaping(Double)->Void)->some View {
        HStack {
            Text(label)
            Spacer()
            Button("−"){action(-1)}.disabled(!canLess)
            Text(String(format:"%.2f m",value)).monospacedDigit()
            Button("+"){action(1)}.disabled(!canMore)
        }
    }
}
