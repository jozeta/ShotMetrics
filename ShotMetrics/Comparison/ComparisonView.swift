import ShotMetricsCore
import SwiftUI

/// Two runs in one picture, and how they are laid out, lined up and paired.
struct ComparisonView: View {
    enum Page { case layout, sync, shots, result }

    @State var model: ComparisonModel
    @State private var playback = Playback()
    @State private var page = Page.layout
    @State private var isDesigning = false
    @State private var isExporting = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var heightClass

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.background)
                .navigationTitle("Comparison")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                    if case .ready = model.state { toolbar }
                }
        }
        .task { await model.load() }
        // A new timeline or sound is a new film. It goes on from the same place.
        .onChange(of: model.source.map { ObjectIdentifier($0.asset) }) { old, _ in reopen(isFirst: old == nil) }
        .previews(model, with: shownSettings, in: playback)
        .fullScreenVideo(playback, range: model.shownRange)
        .onDisappear { playback.close() }
        .fullScreenCover(isPresented: $isDesigning) { DesignerView(model: DesignerModel(editor: model)) }
        .fullScreenCover(isPresented: $isExporting) { ExportView(model: ExportModel(editor: model)) }
        .saveErrorAlert(model)
    }

    private var shownSettings: ExportSettings {
        var settings = model.exportSettings
        settings.hasOverlay = true
        return settings
    }

    private func reopen(isFirst: Bool) {
        guard let source = model.source else { return }
        let place = playback.seconds, wasPlaying = playback.isPlaying
        if isFirst { return playback.open(model) }
        playback.open(source)
        playback.trim = model.shownRange
        playback.seek(to: min(place, model.shownRange.upperBound))
        if wasPlaying { playback.play() }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Undo", systemImage: "arrow.uturn.backward") { model.undo() }.disabled(!model.canUndo)
            Button("Redo", systemImage: "arrow.uturn.forward") { model.redo() }.disabled(!model.canRedo)
        }
        ToolbarItemGroup(placement: .bottomBar) {
            Button("Overlay", systemImage: "text.below.photo") {
                playback.pause()
                isDesigning = true
            }
            .labelStyle(.titleAndIcon)
            .accessibilityIdentifier("comparison-overlay")
            Spacer()
            Button("Export", systemImage: "square.and.arrow.up") {
                playback.pause()
                isExporting = true
            }
            .labelStyle(.titleAndIcon)
            .disabled(model.isBuilding)
            .accessibilityIdentifier("comparison-export")
        }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .loading:
            ProgressView("Finding the beep and the shots…")
        case .failed(let error):
            ContentUnavailableView {
                Label("These runs can't be compared", systemImage: "rectangle.split.2x1.slash")
            } description: {
                Text(verbatim: error.localizedDescription)
            } actions: {
                Button("Try again") { Task { await model.load() } }.buttonStyle(.borderedProminent).foregroundStyle(Theme.onAccent)
            }
        case .ready:
            if heightClass == .compact {
                HStack(spacing: 0) {
                    VStack(spacing: 0) { film }
                    VStack(spacing: 0) { settings }.frame(maxWidth: 400)
                }
            } else {
                VStack(spacing: 0) {
                    VStack(spacing: 0) { film }.containerRelativeFrame(.vertical) { height, _ in height * 0.42 }
                    settings
                }
            }
        }
    }

    // MARK: The film

    @ViewBuilder private var film: some View {
        ComparisonPicture(model: model, playback: playback, settings: shownSettings, canAlign: isAligning)
        HStack(spacing: 4) {
            Button { playback.toggle() } label: {
                Label(playback.isPlaying ? "Pause" : "Play", systemImage: playback.isPlaying ? "pause.fill" : "play.fill")
                    .labelStyle(.iconOnly)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            Slider(value: Binding { min(playback.seconds, model.shownRange.upperBound) } set: { seconds in
                playback.pause()
                playback.seek(to: seconds)
            }, in: model.shownRange) { Text("Place in the video") }
            Menu {
                Picker("Speed", selection: $playback.speed) {
                    ForEach(Playback.speeds, id: \.self) { Text(verbatim: "\($0.formatted())×").tag($0) }
                }
            } label: {
                Text(verbatim: "\(playback.speed.formatted())×").monospacedDigit().frame(minWidth: 52, minHeight: 44)
            }
            .accessibilityLabel("Speed")
        }
        .padding(.horizontal, 12)
    }

    private var isAligning: Bool { page == .layout && model.document.arrangement == .ghost }

    // MARK: Settings

    @ViewBuilder private var settings: some View {
        Picker("Settings", selection: $page) {
            Text("Layout").tag(Page.layout)
            Text("Sync").tag(Page.sync)
            Text("Shots").tag(Page.shots)
            Text("Result").tag(Page.result)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
        .padding(.bottom, 4)
        Form {
            Group {
                switch page {
                case .layout: LayoutPage(model: model)
                case .sync: SyncPage(model: model)
                case .shots: PairsPage(model: model)
                case .result: ResultPage(model: model)
                }
            }
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 6, for: .scrollContent)
    }
}

/// The film, where a see-through run can be moved into place with the fingers.
private struct ComparisonPicture: View {
    let model: ComparisonModel
    let playback: Playback
    let settings: ExportSettings
    let canAlign: Bool
    @GestureState private var isTouching = false
    @State private var start: GhostSettings?

    var body: some View {
        let layout = model.layout(for: settings)
        GeometryReader { space in
            let ratio = Double(layout.width) / Double(layout.height)
            let width = min(space.size.width, space.size.height * ratio), size = CGSize(width: width, height: width / ratio)
            VideoPicture(playback: playback)
                .overlay(alignment: .bottomTrailing) { FullScreenButton(playback: playback, isOnPicture: true) }
                .frame(width: size.width, height: size.height)
                .contentShape(.rect)
                .onTapGesture { playback.toggle() }
                .gesture(aligning(in: size), isEnabled: canAlign)
                .position(x: space.size.width / 2, y: space.size.height / 2)
        }
        .padding(.horizontal, 12)
        .onChange(of: isTouching) { _, isTouching in if !isTouching { finish() } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Video")
        .accessibilityIdentifier("comparison-picture")
    }

    private func aligning(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .simultaneously(with: MagnifyGesture(minimumScaleDelta: 0.01))
            .simultaneously(with: RotateGesture(minimumAngleDelta: .degrees(1)))
            .updating($isTouching) { _, isTouching, _ in isTouching = true }
            .onChanged { value in
                let start = start ?? model.document.ghost
                self.start = start
                let (drag, pinch, turn) = (value.first?.first, value.first?.second, value.second)
                model.change(isFinal: false) { document in
                    document.ghost.x = clamp(start.x + (drag?.translation.width ?? 0) / size.width, -1...1)
                    document.ghost.y = clamp(start.y + (drag?.translation.height ?? 0) / size.height, -1...1)
                    document.ghost.scale = clamp(start.scale * (pinch.map { Double($0.magnification) } ?? 1), GhostSettings.scales)
                    document.ghost.rotation = clamp(start.rotation + (turn?.rotation.degrees ?? 0), GhostSettings.rotations)
                }
            }
            .onEnded { _ in finish() }
    }

    private func finish() {
        guard start != nil else { return }
        start = nil
        model.change { _ in }
    }

    private func clamp(_ value: Double, _ range: ClosedRange<Double>) -> Double {
        value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : range.lowerBound
    }
}

extension RunSide {
    /// Together with the letter, as colour never is the only sign.
    var colour: Color { self == .first ? Theme.accent : Theme.second }
}

/// The letter of a run in its colour.
struct RunLetter: View {
    let side: RunSide

    var body: some View {
        Text(verbatim: side.letter)
            .font(.footnote.weight(.heavy))
            .foregroundStyle(Theme.background)
            .frame(width: 22, height: 22)
            .background(side.colour, in: .rect(cornerRadius: 5))
    }
}
