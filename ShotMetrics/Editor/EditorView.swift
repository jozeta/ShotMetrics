import AVFoundation
import ShotMetricsCore
import SwiftUI

/// The video, the waveform with its markers, and the list of shots. What is selected in one is selected in all.
struct EditorView: View {
    @State var model: EditorModel
    @State private var playback = Playback()
    @State private var visibleSeconds = 6.0
    @State private var isLooping = false
    @State private var isShowingDetails = false
    @State private var isTakingTimes = false
    @State private var isDesigning = false
    @State private var isExporting = false
    @State private var isCommenting = false
    @State private var needed: ProReason?
    /// The list of shots is folded away, so that the video and the sound fill the screen.
    @AppStorage("hidesShotList") private var hidesShots = false
    @State private var width = 0.0
    @AppStorage("showsOverlayInEditor") private var showsOverlay = true
    @Environment(\.verticalSizeClass) private var heightClass

    /// Where the selected marker is. The playhead follows when either changes.
    private struct Focus: Equatable {
        let marker: MarkerReference?
        let seconds: Double?
        let requests: Int
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
            .navigationTitle("Times")
            .navigationBarTitleDisplayMode(.inline)
            // Swiping back from the edge would take over the drag of the start handle. Done leads back.
            .navigationBarBackButtonHidden(model.isTrimming)
            .toolbar {
                if case .ready = model.state {
                    if model.session.videoIsRemoved { undoButtons } else { toolbar }
                }
            }
            .task { await model.load() }
            // Also covers a video that was only found after trying again.
            .onChange(of: model.video, initial: true) { _, video in
                guard video != nil else { return }
                playback.openVideo(of: model)
                // The run starts at the beep, so that is what the user wants to see first.
                if let beep = model.document.markers.beep { playback.seek(to: model.seconds(of: beep.position)) }
            }
            .onChange(of: Focus(
                marker: model.selection, seconds: model.selectedSeconds, requests: model.focusRequests
            )) { _, focus in
                if let seconds = focus.seconds {
                    playback.pause()
                    playback.seek(to: seconds)
                } else {
                    isLooping = false
                }
                playback.clip = model.clip(.chosen)
                updateLoop()
            }
            .onChange(of: isLooping) { updateLoop() }
            .onChange(of: model.document.trim, initial: true) { _, trim in
                playback.trim = trim
                // Never plays what was just cut away.
                if playback.clip != nil { playback.clip = model.clip(.chosen) }
            }
            .onDisappear { playback.close() }
            .sheet(isPresented: $isShowingDetails) { RunDetailsView(model: model) }
            .sheet(isPresented: $isTakingTimes) { TimerTimesView(model: model) }
            .previews(model, with: previewSettings, in: playback)
            .fullScreenVideo(playback, range: model.shownRange)
            .fullScreenCover(isPresented: $isDesigning) { DesignerView(model: DesignerModel(editor: model)) }
            .fullScreenCover(isPresented: $isExporting) { ExportView(model: ExportModel(editor: model)) }
            .sheet(item: $needed) { ProView(reason: $0) }
            .fullScreenCover(isPresented: $isCommenting) { CommentsView(model: CommentsModel(editor: model)) }
            .hearsComments(of: model, in: playback)
            .saveErrorAlert(model)
    }

    /// All of the picture, whatever the export will show of it.
    private var previewSettings: ExportSettings {
        var settings = model.exportSettings
        settings.aspect = .original
        settings.hasOverlay = showsOverlay
        return settings
    }

    /// Half a second on each side, enough to hear the sounds around it.
    private func updateLoop() {
        guard isLooping, let middle = model.selectedSeconds else {
            playback.loop = nil
            return
        }
        // A sound can start a little before the picture.
        let start = max(0, middle - 0.5)
        playback.loop = start...max(start, min(max(model.duration, middle), middle + 0.5))
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .analysing:
            ProgressView("Finding the beep and the shots…")
        case .failed(let error):
            ContentUnavailableView {
                Label("This recording couldn't be analysed", systemImage: "waveform.slash")
            } description: {
                Text("The video hasn't been changed.")
                Text(verbatim: error.localizedDescription).font(.footnote)
            } actions: {
                Button("Try again") { Task { await model.load() } }
                    .buttonStyle(.borderedProminent)
                    .foregroundStyle(Theme.onAccent)
            }
        case .ready where model.session.videoIsRemoved:
            TimesWithoutVideo(model: model, isShowingDetails: $isShowingDetails)
        case .ready:
            if heightClass == .compact {
                // Held sideways, there is no height for everything on top of each other.
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        picture
                        controls
                    }
                    VStack(spacing: 4) {
                        timeline(magnifierIsBelow: true).frame(minHeight: 130, maxHeight: hidesShots ? .infinity : 130)
                        shots
                    }
                }
            } else {
                VStack(spacing: 4) {
                    picture.containerRelativeFrame(.vertical) { height, _ in pictureHeight(of: height) }
                    controls
                    timeline(magnifierIsBelow: false).frame(minHeight: 150, maxHeight: hidesShots ? .infinity : 150)
                    shots
                }
                .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
            }
        }
    }

    @ViewBuilder private var shots: some View {
        MarkerTools(model: model, playback: playback)
        ShotListHandle(model: model, isFolded: $hidesShots)
        if !hidesShots { ShotList(model: model, isShowingDetails: $isShowingDetails) }
    }

    /// Without the list, the picture is as large as it can be from edge to edge, and the sound gets the rest.
    private func pictureHeight(of height: CGFloat) -> CGFloat {
        guard hidesShots, let size = model.source?.size, size.width > 0, size.height > 0 else { return height * 0.27 }
        return min(CGFloat(width) * size.height / size.width, height * 0.4)
    }

    private var picture: some View {
        VideoPicture(playback: playback)
            .onTapGesture { playback.toggle() }
            .accessibilityElement()
            .accessibilityLabel("Video")
            .accessibilityAddTraits(.startsMediaSession)
            .accessibilityAction { playback.toggle() }
            .fullScreenButton(playback)
    }

    private var controls: some View {
        PlaybackControls(model: model, playback: playback, isLooping: $isLooping)
    }

    private func timeline(magnifierIsBelow: Bool) -> some View {
        WaveformTimeline(
            model: model, playback: playback, magnifierIsBelow: magnifierIsBelow, visibleSeconds: $visibleSeconds
        )
            // The magnifier reaches over what is next to the timeline.
            .zIndex(1)
    }

    /// The next steps, once the times are right. In words, because no picture says "overlay".
    @ViewBuilder private var nextSteps: some View {
        Button("Comment") {
            playback.pause()
            // What was made with Pro can still be seen and deleted.
            if ProStore.shared.entitlements.allows(.comments) || !model.comments.isEmpty {
                isCommenting = true
            } else {
                needed = .feature(.comments)
            }
        }
        .disabled(model.source == nil)
        .accessibilityIdentifier("comment")
        Button("Overlay") {
            playback.pause()
            isDesigning = true
        }
        .disabled(model.source == nil)
        .accessibilityIdentifier("design-overlay")
        Button("Export") {
            playback.pause()
            isExporting = true
        }
        .disabled(model.source == nil)
        .accessibilityIdentifier("export")
    }

    private var undoButtons: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("Undo", systemImage: "arrow.uturn.backward") { model.undo() }.disabled(!model.canUndo)
            Button("Redo", systemImage: "arrow.uturn.forward") { model.redo() }.disabled(!model.canRedo)
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if heightClass == .compact {
            ToolbarItemGroup(placement: .topBarTrailing) { nextSteps }
        } else {
            ToolbarItemGroup(placement: .bottomBar) { nextSteps }
        }
        undoButtons
        ToolbarItemGroup(placement: .topBarTrailing) {
            Menu("More", systemImage: "ellipsis.circle") {
                Section {
                    Button("Add shot here", systemImage: "plus") { model.addShot(atSeconds: playback.seconds) }
                    Button("Set beep here", systemImage: "bell") { model.setBeep(atSeconds: playback.seconds) }
                    Button("Times from a timer", systemImage: "stopwatch") {
                        playback.pause()
                        isTakingTimes = true
                    }
                    Toggle("Snap to sounds", isOn: $model.snaps)
                    Toggle("Show the overlay", isOn: $showsOverlay)
                }
                Section {
                    Button("Start the video here") { model.trimStart(atSeconds: playback.seconds) }
                    Button("End the video here") { model.trimEnd(atSeconds: playback.seconds) }
                    if model.document.trim != nil {
                        Button("Show the whole video") { model.removeTrim() }
                    }
                }
            }
        }
    }
}

extension DisplayTime {
    var localizedText: String {
        text(decimalSeparator: Locale.current.decimalSeparator ?? ".")
    }
}
