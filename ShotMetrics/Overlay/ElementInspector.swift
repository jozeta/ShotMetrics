import ShotMetricsCore
import SwiftUI

/// All settings of one element.
struct ElementInspector: View {
    enum Page { case look, timing, place }

    let model: DesignerModel
    let element: OverlayElement
    let playback: Playback
    @State private var page = Page.look

    var body: some View {
        VStack(spacing: 6) {
            header
            Picker("Settings", selection: $page) {
                Text("Look").tag(Page.look)
                Text("Timing").tag(Page.timing)
                Text("Place").tag(Page.place)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            if !element.isHidden, !model.isVisible(element.id, at: playback.seconds) {
                Text(hiddenReason).font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
            }
            Form {
                Group {
                    switch page {
                    case .look: LookPage(model: model, element: element)
                    case .timing: TimingPage(model: model, element: element, playback: playback)
                    case .place: PlacePage(model: model, element: element)
                    }
                }
                .card()
            }
            .compactList()
        }
    }

    /// Says why there is nothing to see, instead of leaving the user to wonder.
    private var hiddenReason: LocalizedStringKey {
        switch element.kind {
        case .shooter, .drill, .text, .tag: "It shows once there is a text."
        case .summary: "It shows after the last shot."
        case .disqualified where element.startSeconds == nil: "It shows after the last shot."
        case .lead: "It shows once both have fired a shot."
        case .division: "It shows once a division is chosen."
        case .lastScore, .points, .hitCounts: "It shows once the shots are scored."
        case .hitFactor where element.startSeconds != nil: "It shows at the time you chose, once every shot is scored."
        case .hitFactor: "It shows after the last shot, once every shot is scored."
        default: "It isn't visible at this moment in the video."
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Button("All elements", systemImage: "chevron.left") { model.select(nil) }
                .labelStyle(.iconOnly)
                .modifier(IconSize())
            Text(element.kind.title).font(.headline).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Button(element.isHidden ? "Show" : "Hide", systemImage: element.isHidden ? "eye.slash" : "eye") {
                model.toggleHidden(element.id)
            }
            .modifier(IconSize())
            Button("Duplicate", systemImage: "plus.square.on.square") { model.duplicateSelected() }.modifier(IconSize())
            Button("Delete", systemImage: "trash", role: .destructive) { model.removeSelected() }.modifier(IconSize())
        }
        .labelStyle(.iconOnly)
        .padding(.horizontal, 8)
    }
}

private struct IconSize: ViewModifier {
    func body(content: Content) -> some View {
        content.frame(minWidth: 44, minHeight: 44).contentShape(.rect)
    }
}

// MARK: - Pages

private struct LookPage: View {
    let model: DesignerModel
    let element: OverlayElement
    @State private var isChoosingLogo = false

    var body: some View {
        if let names = model.editor.sideNames {
            Section {
                Picker("Run", selection: model.binding(element, \.side)) {
                    ForEach(RunSide.allCases, id: \.self) { Text(verbatim: "\($0.letter), \(names[$0])").tag($0) }
                }
                .accessibilityIdentifier("element-run")
            }
        }
        content
        if ![.logo, .icon].contains(element.kind) { letters }
        colours
        shape
    }

    @ViewBuilder private var content: some View {
        switch element.kind {
        case .text, .tag:
            Section {
                TextField("Text", text: quick(\.text), axis: .vertical).lineLimit(1...4)
            }
        case .facts, .summary:
            Section("Shows") {
                ForEach(OverlayFact.allCases, id: \.self) { fact in
                    Toggle(fact.title, isOn: Binding { element.facts.contains(fact) } set: { isOn in
                        model.change { $0.facts = isOn ? $0.facts + [fact] : $0.facts.filter { $0 != fact } }
                    })
                }
            }
        case .disqualified:
            Section {
                LabeledContent("Reason") {
                    TextField("Reason", text: quick(\.text), axis: .vertical)
                        .lineLimit(1...3)
                        .multilineTextAlignment(.trailing)
                        .accessibilityIdentifier("dq-reason")
                }
                if model.editor.sideNames == nil {
                    Toggle("Darken the video", isOn: model.binding(element, \.darkensVideo))
                }
            }
        case .hitFactor:
            ResultLookEditor(look: model.binding(element, \.resultLook))
        case .shooter, .drill:
            // The names of compared runs are changed where each of them is edited.
            if let run = model.editor as? EditorModel { NameEditor(model: run) }
        case .splitList:
            Section {
                Stepper(value: model.binding(element, \.maximumLines), in: 1...20) {
                    LabeledContent("Rows") { Text(verbatim: "\(element.maximumLines)").monospacedDigit() }
                }
                Toggle("Newest shot first", isOn: model.binding(element, \.isFeed))
            }
            Section("Shows") {
                ForEach(OverlayListColumn.allCases, id: \.self) { column in
                    Toggle(column.title, isOn: Binding { element.columns.contains(column) } set: { isOn in
                        model.change { $0.columns = isOn ? $0.columns + [column] : $0.columns.filter { $0 != column } }
                    })
                }
                scoring
            }
        case .icon:
            IconChoice(icon: model.binding(element, \.icon))
        case .logo:
            Section {
                Button("Choose another picture") { isChoosingLogo = true }
            }
            .modifier(LogoPicker(isPresented: $isChoosingLogo) { id in
                model.setLogo(id, for: element.id)
            })
        case .countdown:
            Section {
                Stepper(value: model.binding(element, \.countdownSeconds), in: 1...10) {
                    LabeledContent("Seconds") { Text(verbatim: "\(element.countdownSeconds)").monospacedDigit() }
                }
            } footer: {
                Text("If the video starts later than this before the beep, the countdown starts there.")
            }
        default:
            if element.kind.label != nil {
                Section {
                    Toggle("Label", isOn: model.binding(element, \.hasLabel))
                    if element.kind.canHaveScore { scoring }
                }
            }
        }
    }

    private var scoring: some View {
        Toggle("Show scoring", isOn: model.binding(element, \.hasScore)).accessibilityIdentifier("show-scores")
    }

    private var letters: some View {
        Section {
            Picker("Font", selection: model.binding(element, \.style.font)) {
                ForEach(OverlayStyle.Font.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("Weight", selection: model.binding(element, \.style.weight)) {
                ForEach(OverlayStyle.Weight.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            if element.kind != .disqualified {
                Picker("Alignment", selection: model.binding(element, \.style.alignment)) {
                    Label("Left", systemImage: "text.alignleft").tag(OverlayStyle.Alignment.leading)
                    Label("Centred", systemImage: "text.aligncenter").tag(OverlayStyle.Alignment.center)
                    Label("Right", systemImage: "text.alignright").tag(OverlayStyle.Alignment.trailing)
                }
            }
        }
    }

    private var colours: some View {
        Section {
            if element.kind != .logo { colour(element.kind == .icon ? "Colour" : "Text colour", quick(\.style.textColour)) }
            colour("Background", quick(\.style.background))
            if element.hasScore || element.showsHits {
                // The same everywhere in the video, so that a colour always means the same thing.
                colour("Colour for A", scoreColour(\.alpha))
                colour("Colour for C", scoreColour(\.charlie))
                colour("Colour for D", scoreColour(\.delta))
                colour("Colour for M", scoreColour(\.miss))
            }
        }
    }

    private var shape: some View {
        Section {
            AmountSlider(title: "Opacity", value: quick(\.style.opacity), range: 0.1...1)
            AmountSlider(title: "Rounded corners", value: quick(\.style.cornerRadius), range: 0...1)
            AmountSlider(title: "Space around", value: quick(\.style.padding), range: 0...1)
            if ![.logo, .disqualified].contains(element.kind) {
                AmountSlider(title: "Outline", value: quick(\.style.outlineWidth), range: 0...0.15)
                if element.style.outlineWidth > 0 { colour("Outline colour", quick(\.style.outlineColour)) }
            }
            Toggle("Shadow", isOn: model.binding(element, \.style.hasShadow))
        }
    }

    private func quick<Value>(_ path: WritableKeyPath<OverlayElement, Value>) -> Binding<Value> {
        model.binding(element, path, isFinal: false)
    }

    private func scoreColour(_ path: WritableKeyPath<OverlayTemplate.ScoreColours, OverlayColour>) -> Binding<OverlayColour> {
        Binding { model.template.scoreColours[keyPath: path] } set: { colour in
            model.changeTemplate(isFinal: false) { $0.scoreColours[keyPath: path] = colour }
        }
    }

    private func colour(_ title: LocalizedStringKey, _ value: Binding<OverlayColour>) -> some View {
        ColorPicker(title, selection: Binding { value.wrappedValue.colour } set: { value.wrappedValue = OverlayColour($0) })
            .frame(minHeight: 44)
    }
}

/// The same as dragging and pinching, for exact values and for VoiceOver.
private struct PlacePage: View {
    let model: DesignerModel
    let element: OverlayElement

    var body: some View {
        Section {
            AmountSlider(title: "From the left", value: place(\.x), range: 0...1)
            AmountSlider(title: "From the top", value: place(\.y), range: 0...1)
            AmountSlider(title: "Size", value: place(\.size), range: OverlayPlacement.sizes)
            VStack(alignment: .leading) {
                LabeledContent("Rotation") {
                    Text(verbatim: "\(Int(element.placement(for: model.aspect).rotation.rounded()))°").monospacedDigit()
                }
                Slider(value: place(\.rotation), in: -180...180, step: 1) { Text("Rotation") }
            }
        } footer: {
            Text("Each shape of video has its own layout.")
        }
    }

    private func place(_ path: WritableKeyPath<OverlayPlacement, Double>) -> Binding<Double> {
        Binding { element.placement(for: model.aspect)[keyPath: path] } set: { value in
            let aspect = model.aspect
            model.change(isFinal: false) { element in
                var place = element.placement(for: aspect)
                place[keyPath: path] = value
                element.setPlacement(place, for: aspect)
            }
        }
    }
}

// MARK: - Controls

private struct AmountSlider: View {
    let title: LocalizedStringKey
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        VStack(alignment: .leading) {
            LabeledContent(title) {
                Text(value, format: .percent.precision(.fractionLength(0))).monospacedDigit()
            }
            Slider(value: $value, in: range) { Text(title) }
        }
    }
}

/// The names belong to the run and not to the design, so they are saved when the user is done typing.
private struct NameEditor: View {
    let model: EditorModel
    @State private var names: RunNames
    @FocusState private var isTyping: Bool

    init(model: EditorModel) {
        self.model = model
        _names = State(initialValue: model.names)
    }

    var body: some View {
        NameFields(names: $names)
            .focused($isTyping)
            .onSubmit(save)
            .onChange(of: isTyping) { _, isTyping in if !isTyping { save() } }
            .onDisappear(perform: save)
            .onChange(of: model.names) { _, new in names = new }
    }

    private func save() {
        if names.trimmed != model.names { model.setNames(names) }
    }
}

extension DesignerModel {
    func binding<Value>(
        _ element: OverlayElement, _ path: WritableKeyPath<OverlayElement, Value>, isFinal: Bool = true
    ) -> Binding<Value> {
        Binding { element[keyPath: path] } set: { value in
            self.change(isFinal: isFinal) { $0[keyPath: path] = value }
        }
    }
}

private struct IconChoice: View {
    @Binding var icon: OverlayIcon

    var body: some View {
        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 8)], spacing: 8) {
                ForEach(OverlayIcon.allCases, id: \.self) { choice in
                    Button { icon = choice } label: {
                        Path(choice.path(in: CGRect(x: 0, y: 0, width: 26, height: 26)))
                            .fill(choice == icon ? Color.black : Color.primary)
                            .frame(width: 26, height: 26)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(choice == icon ? Theme.accent : Theme.surface, in: .rect(cornerRadius: 8))
                    }
                    .accessibilityLabel(Text(choice.title))
                    .accessibilityAddTraits(choice == icon ? .isSelected : [])
                }
            }
            .buttonStyle(.borderless)
        } footer: {
            Text("To use an icon of your own, add it as a picture. One with a transparent background looks best.")
        }
    }
}
