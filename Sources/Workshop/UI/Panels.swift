import SwiftUI
import BTDesign

// MARK: - Top bar

/// The vehicle name in the middle with the file buttons beside it, a tab under the name that drops down the description,
/// and the test button on the right. Empty space drags the window.
struct TopBar: View {
    @ObservedObject var store: WorkshopStore
    /// Twice the distance from the window top to the centre of the close button, so the two line up.
    static let height: CGFloat = 42
    static let nameWidth: CGFloat = 300
    /// Save, new and library to the right of the name. The same width is left empty on the other side so the name stays centred.
    private static let fileButtonsWidth: CGFloat = 10+3*30+2*2
    @FocusState private var naming: Bool

    var body: some View {
        ZStack {
            WindowDragArea()
            HStack {
                Spacer()
                TestButton { store.enterTestingGround() }
            }
            .padding(.horizontal,Theme.margin)
            HStack(spacing:0) {
                Color.clear.frame(width:Self.fileButtonsWidth,height:1).allowsHitTesting(false)
                nameField
                fileButtons.frame(width:Self.fileButtonsWidth,alignment:.trailing)
            }
        }
        .frame(height:Self.height)
        .background(LinearGradient(colors:[Color.black.opacity(0.62),Color.black.opacity(0.38)],startPoint:.top,endPoint:.bottom))
        .overlay(alignment:.bottom) { Rectangle().fill(Theme.edge).frame(height:1) }
    }

    private var fileButtons: some View {
        HStack(spacing:2) {
            SymbolButton(symbol:"square.and.arrow.down",help:store.isDirty ? "Save (unsaved changes)  ⌘S" : "Save  ⌘S",badge:store.isDirty) { store.save() }
            SymbolButton(symbol:"plus.square",help:"New design  ⌘N") { store.newDesign() }
            SymbolButton(symbol:"books.vertical",help:"Design library  ⌘O") { store.openLibrary() }
        }
    }

    private var nameField: some View {
        HStack(spacing:7) {
            Image(systemName:"pencil").font(.system(size:11,weight:.semibold)).foregroundColor(naming ? Theme.accent : Theme.tertiary)
            TextField("Vehicle name",text:$store.design.name)
                .textFieldStyle(.plain)
                .font(.system(size:13,weight:.semibold))
                .foregroundColor(Theme.text)
                .multilineTextAlignment(.center)
                .focused($naming)
                .onSubmit { naming = false }
                .onExitCommand { naming = false }
            Color.clear.frame(width:11,height:1)
        }
        .padding(.horizontal,10)
        .frame(width:Self.nameWidth,height:28)
        .background(RoundedRectangle(cornerRadius:7,style:.continuous).fill(naming ? Color.black.opacity(0.4) : Theme.well))
        .overlay(RoundedRectangle(cornerRadius:7,style:.continuous).strokeBorder(naming || store.descriptionOpen ? Theme.accent.opacity(0.6) : Theme.edge,lineWidth:1))
        .help("Vehicle name")
        .overlay(alignment:.bottom) {
            DescriptionTab(open:store.descriptionOpen) {
                withAnimation(.spring(response:0.28,dampingFraction:0.9)) { store.descriptionOpen.toggle() }
            }
            .offset(y:9)
        }
    }
}

/// The small tab hanging from the middle of the name field that drops the description down.
struct DescriptionTab: View {
    let open: Bool
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action:action) {
            Image(systemName:"chevron.down").font(.system(size:8,weight:.heavy))
                .rotationEffect(.degrees(open ? 180 : 0))
                .foregroundColor(open || hovering ? Theme.accent : Theme.secondary)
                .frame(width:34,height:13)
                .background(Capsule().fill(Color(white:hovering ? 0.2 : 0.14)))
                .overlay(Capsule().strokeBorder(open ? Theme.accent.opacity(0.6) : Theme.edge,lineWidth:1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(open ? "Hide description" : "Show description")
        .accessibilityLabel(open ? "Hide description" : "Show description")
    }
}

/// The design's description, dropped down below the name field.
struct DescriptionPanel: View {
    @ObservedObject var store: WorkshopStore
    @FocusState private var writing: Bool
    static let width: CGFloat = 340

    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                SectionLabel("Description")
                Spacer()
                Text(count).font(.system(size:10.5).monospacedDigit()).foregroundColor(Theme.tertiary)
            }
            ZStack(alignment:.topLeading) {
                if store.design.description.isEmpty {
                    Text("Role, era, crew notes, what it’s for…")
                        .font(.system(size:12.5)).foregroundColor(Theme.tertiary)
                        .padding(.horizontal,5).padding(.vertical,1)
                        .allowsHitTesting(false)
                }
                TextEditor(text:$store.design.description)
                    .font(.system(size:12.5))
                    .foregroundColor(Theme.text)
                    .scrollContentBackground(.hidden)
                    .focused($writing)
            }
            .padding(6)
            .frame(height:112)
            .background(RoundedRectangle(cornerRadius:7,style:.continuous).fill(writing ? Color.black.opacity(0.35) : Theme.well))
            .overlay(RoundedRectangle(cornerRadius:7,style:.continuous).strokeBorder(writing ? Theme.accent.opacity(0.5) : Theme.edge,lineWidth:1))
        }
        .padding(12)
        .frame(width:Self.width)
        .panelBackground()
        .onExitCommand(perform:close)
        .onAppear { DispatchQueue.main.async { writing = true } }
    }
    private var count: String {
        let words = store.design.description.split(whereSeparator:{ $0.isWhitespace }).count
        return words == 1 ? "1 word" : "\(words) words"
    }
    private func close() {
        withAnimation(.spring(response:0.28,dampingFraction:0.9)) { store.descriptionOpen = false }
    }
}

// MARK: - Panel frame

struct PanelHeader: View {
    let title: String
    let collapseSymbol: String
    let collapseHelp: String
    var trailingCollapse = true
    let collapse: () -> Void
    var body: some View {
        HStack {
            if !trailingCollapse { SymbolButton(symbol:collapseSymbol,help:collapseHelp,size:26,action:collapse) }
            SectionLabel(title)
            Spacer()
            if trailingCollapse { SymbolButton(symbol:collapseSymbol,help:collapseHelp,size:26,action:collapse) }
        }
        .padding(.leading,trailingCollapse ? 12 : 6).padding(.trailing,trailingCollapse ? 6 : 12).padding(.top,6).padding(.bottom,2)
    }
}

/// A collapsed panel: a slim rail of icons that reopens it.
struct PanelRail<Content: View>: View {
    let expandSymbol: String
    let expandHelp: String
    let expand: () -> Void
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing:6) {
            SymbolButton(symbol:expandSymbol,help:expandHelp,size:32,action:expand)
            Rectangle().fill(Theme.edge).frame(width:24,height:1).padding(.vertical,2)
            content
            Spacer(minLength:0)
        }
        .padding(.vertical,8)
        .frame(width:Theme.panelWidth.rail)
        .frame(maxHeight:.infinity)
        .panelBackground()
    }
}

// MARK: - Parts library (left)

struct PartsPanel: View {
    @ObservedObject var store: WorkshopStore
    private let columns = Array(repeating:GridItem(.flexible(),spacing:8),count:3)

    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            PanelHeader(title:"Parts library",collapseSymbol:"sidebar.left",collapseHelp:"Hide parts library  ⌘[") {
                withAnimation(.spring(response:0.3,dampingFraction:0.88)) { store.partsOpen = false }
            }
            HStack(spacing:6) {
                ForEach(PartCategory.allCases,id:\.self) { c in
                    GlyphButton(glyph:Glyph.category(c)!,selected:store.category == c,size:40,iconSize:24,help:c.title) {
                        store.category = c
                    }
                }
                Spacer(minLength:0)
            }
            .padding(.horizontal,12).padding(.top,4)
            Text(store.category.title).font(.system(size:13,weight:.semibold)).foregroundColor(Theme.text)
                .padding(.horizontal,12).padding(.top,10).padding(.bottom,8)
            ScrollView {
                if store.category == .turrets {
                    TurretShelf(store:store).padding(.horizontal,12)
                } else { LazyVGrid(columns:columns,spacing:8) {
                    ForEach(PartCatalog.parts(in:store.category)) { part in
                        PartTile(part:part,selected:store.selectedPart == part.id) { store.selectPart(part.id) }
                    }
                }
                .padding(.horizontal,12).padding(.bottom,12) }
            }
            .scrollIndicators(.never)
            if let id = store.selectedPart, let part = PartCatalog.part(id), part.category == store.category {
                PartCard(part:part).padding(12).transition(.opacity)
            }
        }
        .frame(width:Theme.panelWidth.parts)
        .frame(maxHeight:.infinity,alignment:.top)
        .panelBackground()
    }
}

struct PartTile: View {
    let part: PartSpec
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action:action) {
            GlyphView(glyph:Glyph.part(part.id) ?? Glyph(),color:selected ? Theme.accent : Theme.text.opacity(hovering ? 1 : 0.8))
                .frame(width:36,height:36)
                .frame(maxWidth:.infinity).frame(height:68)
                .background(RoundedRectangle(cornerRadius:9,style:.continuous).fill(selected ? Theme.accent.opacity(0.14) : (hovering ? Theme.hover : Theme.well)))
                .overlay(RoundedRectangle(cornerRadius:9,style:.continuous).strokeBorder(selected ? Theme.accent.opacity(0.6) : Theme.edge,lineWidth:1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(part.name)
        .accessibilityLabel(part.name)
    }
}

struct PartCard: View {
    let part: PartSpec
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            Text(part.name).font(.system(size:13,weight:.semibold)).foregroundColor(Theme.text)
            Text(part.summary).font(.system(size:11.5)).foregroundColor(Theme.secondary).fixedSize(horizontal:false,vertical:true)
            VStack(spacing:4) {
                ForEach(part.figures,id:\.label) { f in
                    HStack {
                        Text(f.label).foregroundColor(Theme.tertiary)
                        Spacer()
                        Text(f.value).foregroundColor(Theme.text).monospacedDigit()
                    }.font(.system(size:11.5))
                }
            }.padding(.top,4)
        }
        .padding(12)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background(RoundedRectangle(cornerRadius:9,style:.continuous).fill(Color.black.opacity(0.22)))
        .overlay(RoundedRectangle(cornerRadius:9,style:.continuous).strokeBorder(Theme.edge,lineWidth:1))
    }
}

// MARK: - Parameters toolbox (right)

struct ParametersPanel: View {
    @ObservedObject var store: WorkshopStore
    /// The picked face or edge's name, with how many more are selected.
    private var formTitle: String? {
        let faces = store.activeFormFaces
        guard let first = faces.first else { return nil }
        return faces.count == 1 ? first.name : first.name+" and \(faces.count-1) more"
    }

    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            PanelHeader(title:"Parameters",collapseSymbol:"sidebar.right",collapseHelp:"Hide parameters  ⌘]",trailingCollapse:false) {
                withAnimation(.spring(response:0.3,dampingFraction:0.88)) { store.parametersOpen = false }
            }
            HStack(spacing:4) {
                ForEach(DesignArea.allCases,id:\.self) { a in
                    GlyphButton(glyph:Glyph.area(a)!,selected:store.area == a,size:52,iconSize:26,help:a.title) { store.select(a) }
                }
            }
            .frame(maxWidth:.infinity)
            .padding(.horizontal,10).padding(.top,4)
            if store.area.components.count > 1 {
                HStack(spacing:3) {
                    ForEach(store.area.components,id:\.self) { c in
                        GlyphButton(glyph:Glyph.component(c)!,selected:store.component == c,size:store.area.components.count > 5 ? 40 : 46,iconSize:22,help:c.title) { store.select(c) }
                    }
                }
                .padding(4)
                .frame(maxWidth:.infinity)
                .background(RoundedRectangle(cornerRadius:10,style:.continuous).fill(Color.black.opacity(0.2)))
                .padding(.horizontal,10).padding(.top,8)
            }
            VStack(alignment:.leading,spacing:1) {
                Text(formTitle ?? (store.component == .engine ? store.design.powertrain.engine.designation : store.component.title))
                    .font(.system(size:16,weight:.semibold)).foregroundColor(Theme.text)
                Text(store.activeFormFace != nil ? store.area.title+" modelling" : (store.area.components.count > 1 ? store.area.title : " ")).font(.system(size:11)).foregroundColor(Theme.tertiary)
            }
            .padding(.horizontal,14).padding(.top,10).padding(.bottom,4)
            ScrollView {
                // A part of the train that is not in the hull shows only the offer to fit it.
                let train = EngineTool.train.contains(store.component)
                let fitted = !train || store.design.powertrain.isFitted(store.component)
                VStack(alignment:.leading,spacing:14) {
                    if train { TrainPartCard(store:store) }
                    if train && fitted { ShaftRoutePanel(store:store) }
                    if fitted {
                        let faces=store.activeFormFaces
                        if !faces.isEmpty { FormAdjustment(faces:faces,store:store) }
                        if store.area == .turret { TurretTools(store:store) }
                        if store.component == .engine { EngineTemplateMenu(store:store) }
                        if store.area != .turret || store.design.mountCount>0 {
                            ForEach(ParameterCatalog.groups(for:store.component).filter { g in
                                g.parameters.contains { !$0.hidesWhenUnavailable || $0.isAvailable(in:store.parameterDesign) }
                            }) { group in
                                VStack(alignment:.leading,spacing:2) {
                                    SectionLabel(group.title).padding(.bottom,2)
                                    ForEach(group.parameters.filter { !$0.hidesWhenUnavailable || $0.isAvailable(in:store.parameterDesign) }) { p in
                                        ParameterRow(parameter:p,store:store)
                                    }
                                }
                            }
                            if store.component == .engine {
                                EngineCurveCard(engine:store.design.powertrain.engine,saved:store.baseline.powertrain.engine)
                            }
                            ReadoutCard(readouts:Readouts.of(store.component,store.parameterDesign))
                        }
                    }
                }
                .padding(.horizontal,14).padding(.top,6).padding(.bottom,14)
            }
            .scrollIndicators(.never)
            .id(store.component)
        }
        .frame(width:Theme.panelWidth.parameters)
        .frame(maxHeight:.infinity,alignment:.top)
        .panelBackground()
    }
}

// MARK: - Library

struct LibraryOverlay: View {
    @ObservedObject var store: WorkshopStore
    private static let dates: RelativeDateTimeFormatter = { let f = RelativeDateTimeFormatter(); f.unitsStyle = .full; return f }()

    var body: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea().onTapGesture { store.libraryOpen = false }
            VStack(alignment:.leading,spacing:0) {
                HStack {
                    SectionLabel("Design library")
                    Spacer()
                    SymbolButton(symbol:"xmark",help:"Close  esc",size:26) { store.libraryOpen = false }
                }
                .padding(.leading,16).padding(.trailing,8).padding(.vertical,8)
                Rectangle().fill(Theme.edge).frame(height:1)
                if store.entries.isEmpty {
                    VStack(spacing:10) {
                        GlyphView(glyph:Glyph.area(.hull)!,color:Theme.tertiary).frame(width:40,height:40)
                        Text("No saved designs yet").font(.system(size:13,weight:.semibold)).foregroundColor(Theme.text)
                        Text("Save the design on the bench with ⌘S and it will appear here.").font(.system(size:12)).foregroundColor(Theme.secondary)
                    }
                    .frame(maxWidth:.infinity,minHeight:220)
                } else {
                    ScrollView {
                        VStack(spacing:2) {
                            ForEach(store.entries) { e in
                                LibraryRow(entry:e,isOpen:e.url.standardizedFileURL == store.fileURL?.standardizedFileURL,detail:Self.dates.localizedString(for:e.modified,relativeTo:Date()),
                                           open:{ store.open(e) },trash:{ store.trash(e) })
                            }
                        }.padding(8)
                    }
                    .frame(maxHeight:360)
                }
                Rectangle().fill(Theme.edge).frame(height:1)
                Text(store.library.directory.path.replacingOccurrences(of:NSHomeDirectory(),with:"~"))
                    .font(.system(size:10.5)).foregroundColor(Theme.tertiary).lineLimit(1).truncationMode(.middle)
                    .padding(.horizontal,16).padding(.vertical,9)
            }
            .frame(width:460)
            .panelBackground()
            .onExitCommand { store.libraryOpen = false }
        }
    }
}

struct LibraryRow: View {
    let entry: DesignLibrary.Entry
    let isOpen: Bool
    let detail: String
    let open: () -> Void
    let trash: () -> Void
    @State private var hovering = false
    var body: some View {
        HStack(spacing:12) {
            GlyphView(glyph:Glyph.area(.hull)!,color:isOpen ? Theme.accent : Theme.secondary).frame(width:26,height:26)
            VStack(alignment:.leading,spacing:2) {
                Text(entry.name).font(.system(size:13,weight:.semibold)).foregroundColor(Theme.text)
                if !entry.description.isEmpty {
                    Text(entry.description.split(whereSeparator:\.isNewline).joined(separator:" "))
                        .font(.system(size:11.5)).foregroundColor(Theme.secondary).lineLimit(1).truncationMode(.tail)
                }
                Text(detail).font(.system(size:11)).foregroundColor(Theme.tertiary)
            }
            Spacer()
            if hovering {
                SymbolButton(symbol:"trash",help:"Move to Trash",size:26,action:trash)
            }
            Image(systemName:"chevron.right").font(.system(size:10,weight:.bold)).foregroundColor(Theme.tertiary)
        }
        .padding(.horizontal,10).padding(.vertical,8)
        .background(RoundedRectangle(cornerRadius:8,style:.continuous).fill(hovering ? Theme.hover : .clear))
        .contentShape(Rectangle())
        .onTapGesture(perform:open)
        .onHover { hovering = $0 }
        .help("Open “\(entry.name)”")
    }
}

// MARK: - Root

struct WorkshopRoot: View {
    @ObservedObject var store: WorkshopStore
    let viewport: ViewportView

    var body: some View {
        ZStack(alignment:.top) {
            viewport.ignoresSafeArea()
            VStack(spacing:0) {
                TopBar(store:store).zIndex(1)
                HStack(alignment:.top,spacing:0) {
                    if store.partsOpen {
                        PartsPanel(store:store).transition(.move(edge:.leading).combined(with:.opacity))
                    } else {
                        PanelRail(expandSymbol:"sidebar.left",expandHelp:"Show parts library  ⌘[",expand:{ open(parts:true) }) {
                            ForEach(PartCategory.allCases,id:\.self) { c in
                                GlyphButton(glyph:Glyph.category(c)!,selected:false,size:34,iconSize:20,help:c.title) { store.category = c; open(parts:true) }
                            }
                        }
                    }
                    VStack { Spacer(); FormToolbar(store:store) }.frame(maxWidth:.infinity)
                    if store.parametersOpen {
                        ParametersPanel(store:store).transition(.move(edge:.trailing).combined(with:.opacity))
                    } else {
                        PanelRail(expandSymbol:"sidebar.right",expandHelp:"Show parameters  ⌘]",expand:{ open(parts:false) }) {
                            ForEach(DesignArea.allCases,id:\.self) { a in
                                GlyphButton(glyph:Glyph.area(a)!,selected:store.area == a,size:34,iconSize:20,help:a.title) { store.select(a); open(parts:false) }
                            }
                        }
                    }
                }
                .padding(Theme.margin)
            }
            .ignoresSafeArea(.container,edges:.top)
            if store.descriptionOpen {
                DescriptionPanel(store:store)
                    .padding(.top,TopBar.height+12)
                    .frame(maxWidth:.infinity,alignment:.top)
                    .ignoresSafeArea(.container,edges:.top)
                    .transition(.move(edge:.top).combined(with:.opacity))
            }
            if let toast = store.toast {
                VStack {
                    Spacer()
                    Label(toast.text,systemImage:toast.warning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.system(size:12.5,weight:.semibold))
                        .foregroundColor(toast.warning ? Theme.warning : Theme.text)
                        .padding(.horizontal,14).padding(.vertical,9)
                        .background(Capsule().fill(Color.black.opacity(0.72)))
                        .overlay(Capsule().strokeBorder(Theme.edge,lineWidth:1))
                        .padding(.bottom,26)
                }
                .allowsHitTesting(false)
                .transition(.move(edge:.bottom).combined(with:.opacity))
                .id(toast.id)
            }
            if store.libraryOpen {
                LibraryOverlay(store:store).transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .animation(.easeOut(duration:0.16),value:store.libraryOpen)
    }
    private func open(parts: Bool) {
        withAnimation(.spring(response:0.3,dampingFraction:0.88)) {
            if parts { store.partsOpen = true } else { store.parametersOpen = true }
        }
    }
}
