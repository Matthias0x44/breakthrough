import SwiftUI
import BTDesign

/// Colours and type for the design GUI: dark glass panels with an amber accent taken from the hall's hazard paint.
enum Theme {
    static let panel = Color(red:0.07,green:0.075,blue:0.074).opacity(0.80)
    static let edge = Color.white.opacity(0.08)
    static let well = Color.white.opacity(0.055)
    static let hover = Color.white.opacity(0.07)
    static let text = Color(white:0.92)
    static let secondary = Color(white:0.62)
    static let tertiary = Color(white:0.42)
    static let accent = Color(red:0.94,green:0.68,blue:0.22)
    static let warning = Color(red:0.98,green:0.50,blue:0.30)
    static let panelWidth = (parts: CGFloat(264), parameters: CGFloat(304), rail: CGFloat(46))
    static let margin: CGFloat = 10
}

/// Small capitals used for section headings.
struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased()).font(.system(size:10,weight:.semibold)).tracking(1.1).foregroundColor(Theme.tertiary)
    }
}

/// The glass behind every panel.
struct PanelBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Theme.panel)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius:12,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:12,style:.continuous).strokeBorder(Theme.edge,lineWidth:1))
            .shadow(color:.black.opacity(0.35),radius:14,y:6)
    }
}
extension View { func panelBackground() -> some View { modifier(PanelBackground()) } }

/// A square button showing a drawn icon, highlighted when selected. Its name shows as a tooltip.
struct GlyphButton: View {
    let glyph: Glyph
    var selected = false
    var size: CGFloat = 36
    var iconSize: CGFloat = 22
    let help: String
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action:action) {
            GlyphView(glyph:glyph,color:selected ? Theme.accent : Theme.text.opacity(hovering ? 1 : 0.78),accent:Theme.accent)
                .frame(width:iconSize,height:iconSize)
                .frame(width:size,height:size)
                .background(RoundedRectangle(cornerRadius:8,style:.continuous)
                    .fill(selected ? Theme.accent.opacity(0.15) : (hovering ? Theme.hover : .clear)))
                .overlay(RoundedRectangle(cornerRadius:8,style:.continuous)
                    .strokeBorder(selected ? Theme.accent.opacity(0.55) : .clear,lineWidth:1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

/// A button showing a system symbol, for generic commands such as save and collapse.
struct SymbolButton: View {
    let symbol: String
    let help: String
    var size: CGFloat = 30
    var badge = false
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action:action) {
            Image(systemName:symbol).font(.system(size:14,weight:.medium))
                .foregroundColor(Theme.text.opacity(hovering ? 1 : 0.8))
                .frame(width:size,height:size)
                .background(RoundedRectangle(cornerRadius:7,style:.continuous).fill(hovering ? Theme.hover : .clear))
                .overlay(alignment:.topTrailing) {
                    if badge { Circle().fill(Theme.accent).frame(width:7,height:7).offset(x:-3,y:3) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

/// The amber button that takes the design out to the testing ground.
struct TestButton: View {
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action:action) {
            HStack(spacing:6) {
                Image(systemName:"flag.checkered").font(.system(size:12,weight:.semibold))
                Text("Test").font(.system(size:12.5,weight:.bold))
            }
            .foregroundColor(Color.black.opacity(0.85))
            .padding(.horizontal,12)
            .frame(height:28)
            .background(RoundedRectangle(cornerRadius:7,style:.continuous).fill(Theme.accent.opacity(hovering ? 1 : 0.88)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Take the design to the testing ground (not built yet)")
        .accessibilityLabel("Test")
    }
}

// MARK: - Parameter rows

/// One parameter: its name and value above the control that edits it.
struct ParameterRow: View {
    let parameter: Parameter
    @ObservedObject var store: WorkshopStore
    @State private var editing = false
    @State private var typed = ""
    @FocusState private var fieldFocused: Bool

    var body: some View {
        let design = store.parameterDesign
        let value = store.value(parameter), available = parameter.isAvailable(in:design)
        VStack(alignment:.leading,spacing:6) {
            HStack(alignment:.firstTextBaseline) {
                Text(parameter.title(in:design)).font(.system(size:12)).foregroundColor(Theme.secondary)
                Spacer(minLength:8)
                if parameter.kind == .number || parameter.kind == .count {
                    if editing {
                        TextField("",text:$typed)
                            .textFieldStyle(.plain).multilineTextAlignment(.trailing)
                            .font(.system(size:12,weight:.semibold).monospacedDigit()).foregroundColor(Theme.text)
                            .frame(width:90).focused($fieldFocused)
                            .onSubmit { commit() }
                            .onExitCommand { editing = false }
                            .onChange(of:fieldFocused) { if !$0 { commit() } }
                    } else {
                        Text(parameter.text(value)).font(.system(size:12,weight:.semibold).monospacedDigit()).foregroundColor(Theme.text)
                            .onTapGesture(count:2) { guard available else { return }; typed = valueText(value); editing = true; fieldFocused = true }
                            .help("Double-click to type a value")
                    }
                }
            }
            switch parameter.kind {
            case .number, .count: ValueSlider(parameter:parameter,range:parameter.range(in:design),value:value) { store.set(parameter,$0) }
            case .choice: ChoiceCycler(parameter:parameter,value:value) { store.set(parameter,$0) }
            case .toggle: HStack { Text(parameter.text(value)).font(.system(size:12,weight:.semibold)).foregroundColor(Theme.text); Spacer(); Switch(on:value >= 0.5) { store.set(parameter,$0 ? 1 : 0) } }
            }
        }
        .padding(.vertical,5)
        .opacity(available ? 1 : 0.38)
        .disabled(!available)
        .help(parameter.help)
    }
    private func valueText(_ v: Double) -> String {
        let shown = parameter.kind == .number ? v*parameter.scale : v
        return String(format:"%.\(parameter.kind == .number ? parameter.decimals : 0)f",shown)
    }
    private func commit() {
        guard editing else { return }
        editing = false
        if let v = parameter.parse(typed) { store.set(parameter,v) }
    }
}

/// A slim slider that snaps to the parameter's step. Counts with few values show their stops.
struct ValueSlider: View {
    let parameter: Parameter
    /// The limits the design allows just now, inside the parameter's widest range.
    let range: ClosedRange<Double>
    let value: Double
    let set: (Double) -> Void
    @State private var hovering = false
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, r = range
            let f = CGFloat((value-r.lowerBound)/max(1e-9,r.upperBound-r.lowerBound))
            let stops = Int(((r.upperBound-r.lowerBound)/parameter.step).rounded())
            ZStack(alignment:.leading) {
                Capsule().fill(Theme.well).frame(height:4)
                Capsule().fill(Theme.accent.opacity(0.85)).frame(width:max(4,f*w),height:4)
                if stops <= 24 {
                    ForEach(0...stops,id:\.self) { k in
                        Circle().fill(Color.white.opacity(0.22)).frame(width:2.5,height:2.5)
                            .offset(x:CGFloat(k)/CGFloat(max(1,stops))*(w-2.5))
                    }
                }
                RoundedRectangle(cornerRadius:3,style:.continuous).fill(Theme.text)
                    .frame(width:hovering ? 9 : 7,height:14)
                    .shadow(color:.black.opacity(0.4),radius:2)
                    .offset(x:min(max(0,f*w-4),w-8))
            }
            .frame(height:18)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).onChanged { g in
                let t = Double(min(max(0,g.location.x/w),1))
                set(r.lowerBound+t*(r.upperBound-r.lowerBound))
            })
            .onHover { hovering = $0 }
        }
        .frame(height:18)
    }
}

/// ‹ choice › with a menu of every option on the label.
struct ChoiceCycler: View {
    let parameter: Parameter
    let value: Double
    let set: (Double) -> Void
    var body: some View {
        let index = Int(value.rounded()), count = parameter.options.count
        HStack(spacing:0) {
            arrow("chevron.left") { set(Double((index-1+count)%count)) }
            Menu {
                ForEach(Array(parameter.options.enumerated()),id:\.offset) { i,option in
                    Button { set(Double(i)) } label: { if i == index { Label(option,systemImage:"checkmark") } else { Text(option) } }
                }
            } label: {
                Text(parameter.options[min(max(index,0),count-1)])
                    .font(.system(size:12,weight:.semibold)).foregroundColor(Theme.text)
                    .frame(maxWidth:.infinity)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden)
            .frame(maxWidth:.infinity)
            arrow("chevron.right") { set(Double((index+1)%count)) }
        }
        .frame(height:26)
        .background(RoundedRectangle(cornerRadius:7,style:.continuous).fill(Theme.well))
    }
    private func arrow(_ symbol: String,_ action: @escaping () -> Void) -> some View {
        Button(action:action) {
            Image(systemName:symbol).font(.system(size:10,weight:.bold)).foregroundColor(Theme.secondary)
                .frame(width:26,height:26).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct Switch: View {
    let on: Bool
    let set: (Bool) -> Void
    var body: some View {
        Capsule().fill(on ? Theme.accent : Theme.well)
            .overlay(Capsule().strokeBorder(Theme.edge,lineWidth:1))
            .frame(width:34,height:18)
            .overlay(alignment:on ? .trailing : .leading) {
                Circle().fill(on ? Color.black.opacity(0.8) : Theme.text).frame(width:12,height:12).padding(3)
            }
            .contentShape(Capsule())
            .onTapGesture { withAnimation(.easeOut(duration:0.15)) { set(!on) } }
            .accessibilityAddTraits(.isButton)
    }
}

/// Derived figures for the selected component, with warnings when the design will not work as drawn.
struct ReadoutCard: View {
    let readouts: [Readout]
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            SectionLabel("Readouts")
            ForEach(readouts) { r in
                VStack(alignment:.leading,spacing:3) {
                    HStack(alignment:.firstTextBaseline) {
                        Text(r.title).font(.system(size:12)).foregroundColor(Theme.secondary)
                        Spacer(minLength:8)
                        Text(r.value).font(.system(size:12,weight:.semibold).monospacedDigit())
                            .foregroundColor(r.warning == nil ? Theme.text : Theme.warning)
                    }
                    if let w = r.warning {
                        Label(w,systemImage:"exclamationmark.triangle.fill")
                            .font(.system(size:11)).foregroundColor(Theme.warning)
                            .fixedSize(horizontal:false,vertical:true)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background(RoundedRectangle(cornerRadius:9,style:.continuous).fill(Color.black.opacity(0.22)))
        .overlay(RoundedRectangle(cornerRadius:9,style:.continuous).strokeBorder(Theme.edge,lineWidth:1))
    }
}
