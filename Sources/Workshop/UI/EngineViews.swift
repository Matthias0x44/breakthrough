import SwiftUI
import AppKit
import BTDesign

/// Power and torque against engine speed, worked out from the engine's parameters. The saved design's curves stay behind
/// as faint dashes, so every change shows what it gave and what it cost. Hover to read any speed.
struct EngineCurveCard: View {
    let engine: Engine
    let saved: Engine?
    @State private var hoverRPM: Double?

    private static let torqueColour = Color(red:0.55,green:0.78,blue:0.86)

    var body: some View {
        let now = EnginePerformance(engine)
        let before = saved.flatMap { $0 == engine ? nil : EnginePerformance($0) }
        let curves = [now.curve]+(before.map { [$0.curve] } ?? [])
        let rpmMax = curves.flatMap { $0.map(\.rpm) }.max() ?? 2000
        let powerMax = niceCeiling(curves.flatMap { $0.map(\.power) }.max() ?? 1)
        let torqueMax = niceCeiling(curves.flatMap { $0.map(\.torque) }.max() ?? 1)
        let point = hoverRPM.map { rpm in now.curve.min { abs($0.rpm-rpm) < abs($1.rpm-rpm) } ?? now.rated }

        VStack(alignment:.leading,spacing:8) {
            HStack(alignment:.firstTextBaseline) {
                SectionLabel("Power curve")
                Spacer()
                if before != nil {
                    Text("dashed: as saved").font(.system(size:10)).foregroundColor(Theme.tertiary)
                }
            }
            HStack(spacing:14) {
                legend(Theme.accent,"Power",readout(point ?? now.rated,power:true))
                legend(Self.torqueColour,"Torque",readout(point ?? now.peakTorque,power:false))
            }
            GeometryReader { geo in
                chart(geo.size,now:now,before:before,point:point,rpmMax:rpmMax,powerMax:powerMax,torqueMax:torqueMax)
            }
            .frame(height:96)
            HStack {
                Text("600").frame(maxWidth:.infinity,alignment:.leading)
                Text(point.map { Readouts.grouped($0.rpm)+" rpm" } ?? "engine speed").foregroundColor(Theme.secondary)
                Text(Readouts.grouped(rpmMax)).frame(maxWidth:.infinity,alignment:.trailing)
            }
            .font(.system(size:10).monospacedDigit()).foregroundColor(Theme.tertiary)
        }
        .padding(12)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background(RoundedRectangle(cornerRadius:9,style:.continuous).fill(Color.black.opacity(0.22)))
        .overlay(RoundedRectangle(cornerRadius:9,style:.continuous).strokeBorder(Theme.edge,lineWidth:1))
    }

    private struct Scale {
        let size: CGSize, rpmMax: Double
        func x(_ rpm: Double) -> CGFloat { CGFloat((rpm-600)/max(1,rpmMax-600))*size.width }
        func y(_ v: Double,_ top: Double) -> CGFloat { size.height-CGFloat(v/top)*size.height }
        func line(_ c: [EnginePoint],_ value: KeyPath<EnginePoint,Double>,_ top: Double) -> Path {
            Path { path in
                for (i,p) in c.enumerated() {
                    let q = CGPoint(x:x(p.rpm),y:y(p[keyPath:value],top))
                    if i == 0 { path.move(to:q) } else { path.addLine(to:q) }
                }
            }
        }
    }
    private func chart(_ size: CGSize,now: EnginePerformance,before: EnginePerformance?,point: EnginePoint?,
                       rpmMax: Double,powerMax: Double,torqueMax: Double) -> some View {
        let s = Scale(size:size,rpmMax:rpmMax)
        return ZStack(alignment:.topLeading) {
            ForEach(0..<4) { i in
                Path { $0.move(to:CGPoint(x:0,y:size.height*CGFloat(i)/3)); $0.addLine(to:CGPoint(x:size.width,y:size.height*CGFloat(i)/3)) }
                    .stroke(Color.white.opacity(i == 3 ? 0.16 : 0.06),lineWidth:1)
            }
            if let b = before {
                s.line(b.curve,\.torque,torqueMax).stroke(Self.torqueColour.opacity(0.45),style:StrokeStyle(lineWidth:1,dash:[3,3]))
                s.line(b.curve,\.power,powerMax).stroke(Theme.accent.opacity(0.5),style:StrokeStyle(lineWidth:1,dash:[3,3]))
            }
            s.line(now.curve,\.torque,torqueMax).stroke(Self.torqueColour,lineWidth:1.6)
            s.line(now.curve,\.power,powerMax).stroke(Theme.accent,lineWidth:2)
            dot(CGPoint(x:s.x(now.peakTorque.rpm),y:s.y(now.peakTorque.torque,torqueMax)),Self.torqueColour)
            dot(CGPoint(x:s.x(now.rated.rpm),y:s.y(now.rated.power,powerMax)),Theme.accent)
            if let p = point {
                Path { $0.move(to:CGPoint(x:s.x(p.rpm),y:0)); $0.addLine(to:CGPoint(x:s.x(p.rpm),y:size.height)) }
                    .stroke(Color.white.opacity(0.35),lineWidth:1)
                dot(CGPoint(x:s.x(p.rpm),y:s.y(p.power,powerMax)),Theme.accent)
                dot(CGPoint(x:s.x(p.rpm),y:s.y(p.torque,torqueMax)),Self.torqueColour)
            }
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let at): hoverRPM = 600+Double(max(0,min(1,at.x/max(1,size.width))))*(rpmMax-600)
            case .ended: hoverRPM = nil
            }
        }
    }

    private func readout(_ p: EnginePoint,power: Bool) -> String {
        power ? Readouts.grouped(p.power)+" hp" : Readouts.grouped(p.torque)+" N·m"
    }
    private func legend(_ colour: Color,_ title: String,_ value: String) -> some View {
        HStack(spacing:5) {
            RoundedRectangle(cornerRadius:1).fill(colour).frame(width:10,height:3)
            Text(title).font(.system(size:11)).foregroundColor(Theme.secondary)
            Text(value).font(.system(size:12,weight:.semibold).monospacedDigit()).foregroundColor(Theme.text)
        }
    }
    private func dot(_ p: CGPoint,_ colour: Color) -> some View {
        Circle().fill(colour).frame(width:6,height:6).position(p)
    }
    /// Rounds the top of an axis up to 1, 2 or 5 times a power of ten, so curves fill most of the height.
    private func niceCeiling(_ v: Double) -> Double {
        let magnitude = pow(10,floor(log10(max(1e-9,v)))), r = v/magnitude
        return (r <= 1 ? 1 : r <= 2 ? 2 : r <= 2.5 ? 2.5 : r <= 5 ? 5 : 10)*magnitude*1.0001
    }
}

/// Starts the engine from a typical engine of its period, kept where it stands in the hull. Undo brings the old one back.
struct EngineTemplateMenu: View {
    @ObservedObject var store: WorkshopStore
    @Environment(\.undoManager) private var undo

    /// Periods in the order the templates first reach them.
    private static let eras: [String] = EngineTemplate.allCases.map(\.era).reduce(into:[]) { if !$0.contains($1) { $0.append($1) } }

    var body: some View {
        let undoManager = undo ?? NSApp.keyWindow?.undoManager
        Menu {
            ForEach(Self.eras,id:\.self) { era in
                let templates = EngineTemplate.allCases.filter { $0.era == era }
                if !templates.isEmpty {
                    Section(era) {
                        ForEach(templates,id:\.self) { t in
                            Button(t.title) { store.applyTemplate(t,undo:undoManager) }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing:6) {
                Image(systemName:"square.stack.3d.up").font(.system(size:11,weight:.semibold))
                Text("Start from a typical engine").font(.system(size:12,weight:.semibold))
                Spacer(minLength:4)
                Image(systemName:"chevron.down").font(.system(size:9,weight:.bold))
            }
            .foregroundColor(Theme.text)
            .padding(.horizontal,10)
            .frame(height:28)
            .background(RoundedRectangle(cornerRadius:7,style:.continuous).fill(Theme.well))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        .help("Replace this engine with a typical one of its period. Undo brings it back.")
    }
}
