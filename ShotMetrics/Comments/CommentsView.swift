import ShotMetricsCore
import SwiftUI

/// Speak and draw over the video. What is drawn shows for a while from where the video was.
struct CommentsView: View {
    @State var model: CommentsModel
    @State private var needed: ProReason?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var heightClass
    @Environment(\.scenePhase) private var scenePhase

    private var playback: Playback { model.playback }

    var body: some View {
        NavigationStack {
            Group {
                if heightClass == .compact {
                    HStack(spacing: 8) {
                        VStack(spacing: 0) {
                            SketchCanvas(model: model)
                            place
                        }
                        VStack(spacing: 4) {
                            tools
                            list
                        }
                        .frame(maxWidth: 380)
                        // A list that touches the edge of the screen would draw its rows under it.
                        .padding(.trailing, 1)
                    }
                } else {
                    VStack(spacing: 4) {
                        SketchCanvas(model: model).containerRelativeFrame(.vertical) { height, _ in height * 0.48 }
                        place
                        tools
                        list
                    }
                }
            }
            .background(Theme.background)
            .navigationTitle("Comments")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        // Not on the button, which goes away when Pro is bought.
        .sheet(item: $needed) { ProView(reason: $0) }
        .previews(model.editor, with: settings, in: playback)
        .hearsComments(of: model.editor, in: playback)
        .onAppear { playback.open(model.editor) }
        .onDisappear {
            model.leave()
            playback.close()
        }
        // The video has ended, or a phone call has stopped it.
        .onChange(of: playback.isPlaying) { _, isPlaying in if !isPlaying { model.stopSpeaking() } }
        .onChange(of: scenePhase) { _, phase in if phase == .background { model.leave() } }
        .saveErrorAlert(model.editor)
        .alert(
            "The comment couldn't be recorded", isPresented: Binding { model.problem != nil } set: { if !$0 { model.problem = nil } },
            presenting: model.problem
        ) { _ in
            Button("OK") {}
        } message: { Text(verbatim: $0.localizedDescription) }
    }

    /// All of the picture, with everything that is drawn on it.
    private var settings: ExportSettings {
        var settings = model.editor.exportSettings
        settings.aspect = .original
        settings.hasOverlay = true
        return settings
    }

    private var place: some View {
        HStack(spacing: 4) {
            Button { playback.toggle() } label: {
                Label(playback.isPlaying ? "Pause" : "Play", systemImage: playback.isPlaying ? "pause.fill" : "play.fill")
                    .labelStyle(.iconOnly)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            Slider(value: Binding { playback.seconds } set: { seconds in
                playback.pause()
                playback.seek(to: seconds)
            }, in: model.editor.shownRange) { Text("Place in the video") }
                .disabled(model.speakingFrom != nil)
        }
        .padding(.horizontal, 12)
    }

    @ViewBuilder private var tools: some View {
        if model.canAdd {
            makingTools
        } else {
            Button { needed = .feature(.comments) } label: {
                Label("Speaking and drawing over a video is a part of Pro.", systemImage: "lock")
                    .font(.footnote)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding(.horizontal, 12)
        }
    }

    private var makingTools: some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                Picker("Shape", selection: $model.shape) {
                    ForEach(Sketch.Shape.allCases, id: \.self) { shape in
                        Label(shape.title, systemImage: shape.symbol).labelStyle(.iconOnly).tag(shape)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("sketch-shape")
                HStack(spacing: 0) {
                    ForEach(Sketch.colours, id: \.self) { colour in swatch(colour) }
                }
            }
            Button {
                if model.speakingFrom == nil { Task { await model.startSpeaking() } } else { model.stopSpeaking() }
            } label: {
                let isSpeaking = model.speakingFrom != nil
                Label(isSpeaking ? "Stop" : "Speak over the video", systemImage: isSpeaking ? "stop.fill" : "mic.fill")
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.bordered)
            .tint(model.speakingFrom == nil ? Theme.accent : .red)
            .accessibilityIdentifier("speak")
        }
        .padding(.horizontal, 12)
        // Fixed rows, like the other tools over the video.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func swatch(_ colour: OverlayColour) -> some View {
        Button { model.colour = colour } label: {
            Circle()
                .fill(Color(red: colour.red, green: colour.green, blue: colour.blue))
                .frame(width: 24, height: 24)
                .padding(4)
                .overlay { if model.colour == colour { Circle().stroke(.white, lineWidth: 2) } }
                .frame(width: 40, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(colour.commentName)
        .accessibilityAddTraits(model.colour == colour ? .isSelected : [])
    }

    private var list: some View {
        List {
            Section {
                ForEach(model.editor.comments) { row($0).card() }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if let problem = model.editor.voiced.problem {
                        Label(
                            "The spoken comments can't be played: \(problem.localizedDescription)", systemImage: "exclamationmark.triangle"
                        )
                    }
                    Text("""
                        Draw on the video with a finger, also while you speak. The video plays without its sound while you speak, and is \
                        turned down behind your voice afterwards. A new comment replaces those that began in the same place.
                        """)
                }
            }
        }
        .compactList()
        .accessibilityIdentifier("comment-list")
    }

    private func row(_ comment: VideoComment) -> some View {
        HStack(spacing: 8) {
            Button {
                playback.pause()
                playback.seek(to: comment.start)
            } label: {
                HStack {
                    Image(systemName: comment.symbol).foregroundStyle(Theme.accent).frame(width: 24)
                    comment.title
                    if model.editor.voiced.unreadable.contains(comment.id) {
                        Label("Can't be played", systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(verbatim: model.editor.clock(atSeconds: comment.start)).monospacedDigit().foregroundStyle(.secondary)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .accessibilityIdentifier("comment-row")
            if case .sketch(let sketch) = comment {
                Menu {
                    Picker("Shown for", selection: Binding { sketch.length } set: { model.editor.showSketch(sketch.id, for: $0) }) {
                        ForEach(Sketch.lengths, id: \.self) { Text(verbatim: "\(Int($0)) s").tag($0) }
                    }
                } label: {
                    Text(verbatim: "\(Int(sketch.length)) s").monospacedDigit().frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                }
                .accessibilityLabel("Shown for")
                .accessibilityValue(Text(verbatim: "\(Int(sketch.length)) s"))
            }
            Button("Delete", systemImage: "trash", role: .destructive) { model.editor.removeComment(comment.id) }
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.primary)
        .disabled(model.speakingFrom != nil)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarLeading) {
            Button("Undo", systemImage: "arrow.uturn.backward") { model.undo() }
                .disabled(!model.canUndo || model.speakingFrom != nil)
            Button("Redo", systemImage: "arrow.uturn.forward") { model.redo() }
                .disabled(!model.canRedo || model.speakingFrom != nil)
        }
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
    }
}

/// The video, with a finger drawing on it. The line under the finger is only a guide: when it is let go, it is drawn as it will be
/// in the exported video.
private struct SketchCanvas: View {
    let model: CommentsModel
    /// Goes back to false by itself, also when the system interrupts the touch, which `onEnded` doesn't tell.
    @GestureState private var isTouching = false

    var body: some View {
        GeometryReader { space in
            let video = model.editor.source?.size ?? CGSize(width: 16, height: 9)
            let scale = min(space.size.width / video.width, space.size.height / video.height)
            let size = CGSize(width: video.width * scale, height: video.height * scale)
            ZStack {
                VideoPicture(playback: model.playback)
                if let sketch = model.drawing {
                    Path(sketch.path(in: CGRect(origin: .zero, size: size))).stroke(
                        Color(red: sketch.colour.red, green: sketch.colour.green, blue: sketch.colour.blue),
                        style: StrokeStyle(lineWidth: Sketch.lineWidth(in: size), lineCap: .round, lineJoin: .round)
                    )
                }
                Color.clear.contentShape(.rect).gesture(drawing(on: size))
            }
            .frame(width: size.width, height: size.height)
            .position(x: space.size.width / 2, y: space.size.height / 2)
        }
        .onChange(of: isTouching) { _, isTouching in if !isTouching { model.finishDrawing() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Video")
        .accessibilityHint("Draw here with a finger. A tap plays or pauses.")
        .accessibilityAction { model.playback.toggle() }
        .accessibilityIdentifier("sketch-canvas")
    }

    private func drawing(on size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isTouching) { _, isTouching, _ in isTouching = true }
            .onChanged { model.draw(to: Sketch.Point(x: $0.location.x / size.width, y: $0.location.y / size.height)) }
            .onEnded { _ in if !model.finishDrawing() { model.playback.toggle() } }
    }
}

extension View {
    /// Plays the recording with its spoken comments, also when they change.
    func hearsComments(of model: EditorModel, in playback: Playback) -> some View {
        modifier(HearsComments(model: model, playback: playback))
    }
}

private struct HearsComments: ViewModifier {
    let model: EditorModel
    let playback: Playback
    /// The sound that the player was opened with.
    @State private var opened: ObjectIdentifier?

    private struct Wanted: Equatable {
        let sound: ObjectIdentifier?
        /// Somebody is speaking, and opening the video would stop it. It is done afterwards.
        let waits: Bool
    }

    func body(content: Content) -> some View {
        let wanted = Wanted(sound: model.voiced.source.map { ObjectIdentifier($0.asset) }, waits: playback.isSilent)
        content
            .onAppear { opened = wanted.sound }
            .onChange(of: wanted) { _, wanted in
                guard !wanted.waits, wanted.sound != opened else { return }
                opened = wanted.sound
                let seconds = playback.seconds
                playback.pause()
                playback.openVideo(of: model)
                playback.seek(to: seconds)
            }
    }
}

extension Sketch.Shape {
    var title: LocalizedStringKey {
        switch self {
        case .line: "Line"
        case .arrow: "Arrow"
        case .circle: "Circle"
        }
    }

    var symbol: String {
        switch self {
        case .line: "scribble"
        case .arrow: "arrow.up.right"
        case .circle: "circle"
        }
    }
}

extension VideoComment {
    var symbol: String {
        switch self {
        case .sketch(let sketch): sketch.shape.symbol
        case .voice: "waveform"
        }
    }

    var title: Text {
        switch self {
        case .sketch(let sketch): Text(sketch.shape.title)
        case .voice(let clip): Text("Voice, \(clip.length.formatted(.number.precision(.fractionLength(1)))) s")
        }
    }
}

extension OverlayColour {
    fileprivate var commentName: LocalizedStringKey {
        switch Sketch.colours.firstIndex(of: self) {
        case 0: "Lime"
        case 1: "White"
        case 2: "Red"
        default: "Blue"
        }
    }
}
