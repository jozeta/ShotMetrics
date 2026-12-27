import ShotMetricsCore
import SwiftUI

/// All settings of one element.
struct ElementInspector: View {
    enum Page { case look, timing, place }

    let model: DesignerModel
    let element: OverlayElement
    let isVisible: Bool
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
            if !isVisible, !element.isHidden {
                Text(hiddenReason).font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
            }
            Form {
                Group {
                    switch page {
                    case .look: LookPage(model: model, element: element)
                    case .timing: TimingPage(model: model, element: element)
                    case .place: PlacePage(model: model, element: element)
                    }
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 4)
        }
    }

    /// Says why there is nothing to see, instead of leaving the user to wonder.
    private var hiddenReason: LocalizedStringKey {
        switch element.kind {
        case .lastScore where !model.showsScores, .points where !model.showsScores, .hitCounts where !model.showsScores,
             .hitFactor where !model.showsScores: "Turn on “Show scoring” among all elements to see it."
        case .shooter, .drill, .text: "It shows once there is a text."
        case .division: "It shows once a division is chosen."
        case .lastScore, .points, .hitCounts: "It shows once the shots are scored."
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
        content
        if ![.logo, .icon].contains(element.kind) { letters }
        colours
        shape
    }

    @ViewBuilder private var content: some View {
        switch element.kind {
        case .text:
            Section {
                TextField("Text", text: quick(\.text), axis: .vertical).lineLimit(1...4)
            }
        case .shooter, .drill:
            NameEditor(model: model.editor)
        case .splitList:
            Section {
                Stepper(value: model.binding(element, \.maximumLines), in: 1...20) {
                    LabeledContent("Rows") { Text(verbatim: "\(element.maximumLines)").monospacedDigit() }
                }
                Toggle("Newest shot first, with its time", isOn: model.binding(element, \.isFeed))
            }
        case .icon:
            IconChoice(icon: model.binding(element, \.icon))
        case .logo:
            Section {
                Button("Choose another picture") { isChoosingLogo = true }
            }
            .modifier(LogoPicker(isPresented: $isChoosingLogo) { id in model.setLogo(id, for: element.id) })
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
                Section { Toggle("Label", isOn: model.binding(element, \.hasLabel)) }
            }
        }
    }

    private var letters: some View {
        Section {
            Picker("Font", selection: model.binding(element, \.style.font)) {
                ForEach(OverlayStyle.Font.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("Weight", selection: model.binding(element, \.style.weight)) {
                ForEach(OverlayStyle.Weight.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("Alignment", selection: model.binding(element, \.style.alignment)) {
                Label("Left", systemImage: "text.alignleft").tag(OverlayStyle.Alignment.leading)
                Label("Centred", systemImage: "text.aligncenter").tag(OverlayStyle.Alignment.center)
                Label("Right", systemImage: "text.alignright").tag(OverlayStyle.Alignment.trailing)
            }
        }
    }

    private var colours: some View {
        Section {
            if element.kind != .logo { colour(element.kind == .icon ? "Colour" : "Text colour", quick(\.style.textColour)) }
            colour("Background", quick(\.style.background))
            if element.kind.showsScores {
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
            if element.kind != .logo {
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

private struct TimingPage: View {
    enum Showing { case always, fromBeep, afterShot }

    let model: DesignerModel
    let element: OverlayElement

    var body: some View {
        // The countdown has a time of its own.
        if element.kind != .countdown { when }
        Section {
            Picker("Animation", selection: model.binding(element, \.animation)) {
                ForEach(OverlayElement.Animation.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        } footer: {
            Text("Animations are part of the video.")
        }
    }

    private var when: some View {
        Section {
            Picker("Show", selection: showing) {
                Text("Always").tag(Showing.always)
                Text("From the beep").tag(Showing.fromBeep)
                Text("Briefly after each shot").tag(Showing.afterShot)
            }
            if case .afterShot(let seconds) = element.showing {
                VStack(alignment: .leading) {
                    LabeledContent("Seconds") {
                        Text(seconds, format: .number.precision(.fractionLength(1))).monospacedDigit()
                    }
                    Slider(value: Binding { seconds } set: { new in
                        model.change(isFinal: false) { $0.showing = .afterShot(seconds: new) }
                    }, in: 0.3...5, step: 0.1) { Text("Seconds") }
                }
            }
        }
    }

    private var showing: Binding<Showing> {
        Binding {
            switch element.showing {
            case .always: .always
            case .fromBeep: .fromBeep
            case .afterShot: .afterShot
            }
        } set: { new in
            model.change { element in
                element.showing = switch new {
                case .always: .always
                case .fromBeep: .fromBeep
                case .afterShot: .afterShot(seconds: 1.5)
                }
            }
        }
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
        Section {
            Button("Bring forward", systemImage: "square.3.layers.3d.top.filled") { model.moveSelected(forward: true) }
                .disabled(!model.canMoveSelected(forward: true))
            Button("Send backward", systemImage: "square.3.layers.3d.bottom.filled") { model.moveSelected(forward: false) }
                .disabled(!model.canMoveSelected(forward: false))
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
