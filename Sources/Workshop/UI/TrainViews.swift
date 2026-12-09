import SwiftUI
import BTDesign

/// Heads each part of the power train: a part not yet in the hull offers to fit it, and a fitted one can be taken out.
struct TrainPartCard: View {
    @ObservedObject var store: WorkshopStore
    @Environment(\.undoManager) private var undo

    var body: some View {
        let part = store.component, undoManager = undo ?? NSApp.keyWindow?.undoManager
        Group {
            if store.design.powertrain.isFitted(part) {
                HStack {
                    Text("Fitted in the hull").foregroundColor(Theme.secondary)
                    Spacer()
                    Button("Remove") { store.removePart(part,undo:undoManager) }
                        .help("Take the "+part.title.lowercased()+" out of the hull, with every shaft to it")
                }
            } else {
                VStack(alignment:.leading,spacing:8) {
                    SectionLabel("Not fitted")
                    Text(Self.blurb(part)).foregroundColor(Theme.secondary).fixedSize(horizontal:false,vertical:true)
                    Button(Self.fitTitle(part)) { store.fitPart(part,undo:undoManager) }
                }
            }
        }
        .controlSize(.small).font(.system(size:11)).frame(maxWidth:.infinity,alignment:.leading)
    }

    static func fitTitle(_ part: Component) -> String {
        switch part {
        case .engine: return "Fit the engine"
        case .gearbox: return "Fit the gearbox"
        case .steering: return "Fit the steering"
        default: return "Fit the final drives"
        }
    }
    static func blurb(_ part: Component) -> String {
        switch part {
        case .engine: return "The hull has no engine. It goes on the floor plate, where you can drag it into place; its parameters build anything from a sleeve-valve six to a gas turbine."
        case .gearbox: return "The gearbox and its clutch stand on the floor plate at the sprocket end, with the bevel housing over the cross shaft."
        case .steering: return "A steering unit bolts to each end of the gearbox's cross shaft. The driver's seat, pedals and controls come with them."
        default: return "A final drive stands against each hull side and turns its sprocket through the plate."
        }
    }
}

/// The shafts that end at the selected part: run one between two fitted flanges, open its route, or take it out.
struct ShaftList: View {
    @ObservedObject var store: WorkshopStore
    @Environment(\.undoManager) private var undo

    var body: some View {
        let p = store.design.powertrain, undoManager = undo ?? NSApp.keyWindow?.undoManager
        let links = ShaftLink.allCases.filter { $0.from == store.component || $0.to == store.component }
        VStack(alignment:.leading,spacing:6) {
            SectionLabel("Shafts")
            ForEach(links,id:\.self) { link in
                HStack(spacing:6) {
                    VStack(alignment:.leading,spacing:1) {
                        Text(link.title).foregroundColor(Theme.text)
                        Text(status(link,p)).foregroundColor(p.isConnected(link) ? Theme.secondary : Theme.warning)
                    }
                    Spacer()
                    if p.isConnected(link) {
                        Button("Route") { store.editShaftRoutes(link) }
                        Button("Remove") { store.disconnect(link,undo:undoManager) }
                    } else {
                        Button("Add shaft") { store.connect(link,undo:undoManager) }.disabled(!p.canConnect(link))
                    }
                }
            }
            Text("Or drag from a ring on one flange to its partner in the cutaway.").foregroundColor(Theme.tertiary)
                .fixedSize(horizontal:false,vertical:true)
        }
        .controlSize(.small).font(.system(size:11)).frame(maxWidth:.infinity,alignment:.leading)
    }

    private func status(_ link: ShaftLink,_ p: Powertrain) -> String {
        if p.isConnected(link) { return "Connected" }
        let missing = [link.from,link.to].filter { !p.isFitted($0) }
        if missing.isEmpty { return "Not connected" }
        return "Fit the "+missing.map { $0 == link.from ? link.fromTitle : link.toTitle }.joined(separator:" and the ")+" first"
    }
}
