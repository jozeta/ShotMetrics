import CoreTransferable
import ShotMetricsCore
import SwiftUI
import UniformTypeIdentifiers

/// Chooses how the video is exported, then exports, saves and shares it.
struct ExportView: View {
    @State var model: ExportModel
    @State private var playback = Playback()
    /// Follows the crop slider. Saved when it is let go.
    @State private var position = 0.5
    @State private var isShowingResult = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.verticalSizeClass) private var heightClass

    var body: some View {
        NavigationStack {
            Group {
                if heightClass == .compact {
                    HStack(spacing: 0) {
                        picture
                        VStack(spacing: 0) { controls }.frame(maxWidth: 420)
                    }
                } else {
                    VStack(spacing: 0) {
                        picture.containerRelativeFrame(.vertical) { height, _ in height * 0.36 }
                        controls
                    }
                }
            }
            .background(Theme.background)
            .navigationTitle("Export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }.disabled(model.isBusy)
                }
            }
        }
        .interactiveDismissDisabled(model.isBusy)
        .previews(model.editor, with: shownSettings, cut: model.cut, isMarked: model.pro.entitlements.marksVideos, in: playback)
        .onChange(of: model.cut.map { ObjectIdentifier($0.source.asset) }) { reopen() }
        .fullScreenVideo(playback, range: model.range)
        .saveErrorAlert(model.editor)
        .sheet(item: $model.needed) { ProView(store: model.pro, reason: $0) }
        .sheet(isPresented: $isShowingResult) {
            if let run { ResultPictureView(editor: run, name: model.fileName) }
        }
        .onAppear(perform: open)
        .onDisappear {
            model.cancel()
            playback.close()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: model.leftApp()
            case .active: model.cameBack()
            default: break
            }
        }
    }

    private var shownSettings: ExportSettings {
        var settings = model.settings
        settings.position = position
        return settings
    }

    private func open() {
        position = model.settings.position
        openRecording()
        // The settings are remembered from the last time.
        model.prepare()
    }

    /// Until there is a cut. What is left out of the export isn't heard here either.
    private func openRecording() {
        playback.open(model.editor, hasVoice: model.settings.leavesOutVoice != true)
    }

    /// Slow motion, highlights or the voice have changed, so this is another video.
    private func reopen() {
        guard let cut = model.cut else { return openRecording() }
        playback.pause()
        playback.open(cut.source)
        playback.trim = cut.range
        playback.seek(to: cut.map.outputTime(atSource: model.editor.openingSeconds) ?? 0)
    }

    /// `nil` for a comparison.
    private var run: EditorModel? { model.editor as? EditorModel }
    private var comparison: ComparisonModel? { model.editor as? ComparisonModel }

    private var picture: some View {
        let layout = model.editor.layout(for: model.settings)
        return VideoPicture(playback: playback)
            .aspectRatio(Double(layout.width) / Double(layout.height), contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal)
            .onTapGesture { playback.toggle() }
            .accessibilityElement()
            .accessibilityLabel("Video")
            .accessibilityAction { playback.toggle() }
            .fullScreenButton(playback)
    }

    @ViewBuilder private var controls: some View {
        if model.isWorking || isFinished {
            ExportProgress(model: model)
        } else {
            settings
        }
    }

    private var isFinished: Bool {
        if case .finished = model.state { true } else { false }
    }

    // MARK: Settings

    private var settings: some View {
        Form {
            Group {
                Section {
                    ExportPurposePicker(settings: $model.settings)
                    Toggle("Overlay", isOn: $model.settings.hasOverlay)
                    if !model.editor.spoken.isEmpty {
                        Toggle("Spoken comments", isOn: Binding { model.settings.leavesOutVoice != true } set: {
                            model.settings.leavesOutVoice = !$0
                        })
                    }
                } footer: {
                    if model.cut?.source.unreadableVoices.isEmpty == false {
                        Label("A spoken comment can't be read and is left out.", systemImage: "exclamationmark.triangle")
                    }
                }
                shape
                EffectsSections(model: model)
                quality
                if let run {
                    dateAndPlace
                    results(of: run)
                }
                if let comparison {
                    Section {
                        ShareTable(
                            pro: model.pro, table: ComparisonTableFile(csv: comparison.csv, name: model.fileName), name: model.fileName,
                            title: "Share the shots as a table (CSV)", needed: $model.needed
                        )
                    }
                }
            }
            .card()
        }
        .compactList()
        .accessibilityIdentifier("export-settings")
        .safeAreaInset(edge: .bottom) { exportButton }
    }

    private var dateAndPlace: some View {
        Section {
            Toggle("Include date and place", isOn: $model.settings.keepsDateAndPlace)
        } footer: {
            if model.settings.hasOverlay, model.editor.template.showsDate {
                Text("The overlay shows the date in the picture, whatever is chosen here.")
            } else {
                Text("Off, the video and the table say nothing about when, where or with what phone it was filmed.")
            }
        }
    }

    private func results(of run: EditorModel) -> some View {
        Section {
            Button("Share the result as a picture", systemImage: "photo") {
                playback.pause()
                isShowingResult = true
            }
            .disabled(run.run.isEmpty)
            .accessibilityIdentifier("result")
            ShareTable(
                pro: model.pro, table: ShotTableFile(run: run.run, hasDate: model.settings.keepsDateAndPlace, name: model.fileName),
                name: model.fileName, title: "Share the shots as a table (CSV)", needed: $model.needed
            )
        }
    }

    private var shape: some View {
        Section {
            ExportShapePicker(settings: $model.settings)
            if model.settings.aspect != .original {
                // Two recordings always fill their places.
                if comparison == nil { ExportFillPicker(settings: $model.settings) }
                if model.settings.fills || comparison != nil {
                    VStack(alignment: .leading) {
                        Text("Part to keep")
                        Slider(value: $position, in: 0...1) { Text("Part to keep") } onEditingChanged: { isEditing in
                            if !isEditing { model.settings.position = position }
                        }
                    }
                }
            }
        }
    }

    private var quality: some View {
        Section {
            ExportQualityPickers(settings: $model.settings)
        } footer: {
            if model.exporter?.layout.isLimited == true {
                Text("The recording has fewer pixels than you chose. It isn't enlarged, because that only makes the file bigger.")
            }
        }
    }

    private func sizeText(_ exporter: VideoExporter) -> String {
        let rate = model.settings.framesPerSecond(source: exporter.source.framesPerSecond)
        return "\(exporter.layout.width) × \(exporter.layout.height), \(Int(rate.rounded())) fps"
    }

    private var exportButton: some View {
        VStack(spacing: 8) {
            if case .failed(let problem) = model.state {
                Label {
                    switch problem {
                    case .diskFull: Text("There isn't enough free storage for the video. Free up some space, or choose a lower resolution.")
                    case .failed(let reason): Text("The export failed: \(reason)")
                    }
                } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                    .font(.footnote)
            }
            if let exporter = model.exporter {
                Text("\(sizeText(exporter)), about \(exporter.estimatedBytes.formatted(.byteCount(style: .file)))")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("export-size")
            }
            FreeVideosLeft(model: model)
            Button {
                playback.pause()
                model.start()
            } label: {
                Text("Export video").font(.headline).frame(maxWidth: 400, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(Theme.onAccent)
            .disabled(model.isCutting)
            .accessibilityIdentifier("export-video")
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(Theme.background)
    }
}

/// What this video is counted as, without Pro.
private struct FreeVideosLeft: View {
    let model: ExportModel

    var body: some View {
        if !model.pro.entitlements.hasPro {
            VStack(spacing: 2) {
                if model.settings.hasOverlay { left("Videos with the overlay", .overlayVideos) }
                if model.settings.effects.map({ $0.slowing != .never }) == true { left("Slow motion videos", .slowVideos) }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    private func left(_ title: LocalizedStringKey, _ allowance: FreeAllowance) -> some View {
        HStack(spacing: 4) {
            Text(title)
            FreeLeft(pro: model.pro, allowance: allowance)
        }
    }
}

/// While exporting, and what to do with the result.
private struct ExportProgress: View {
    let model: ExportModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 20) {
            Spacer(minLength: 0)
            switch model.state {
            case .working(let done):
                ProgressView(value: done) {
                    Text("Exporting…")
                } currentValueLabel: {
                    Text(done, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                }
                Text("Keep the app open. If you leave it, the export starts over when you come back.")
                    .font(.footnote).foregroundStyle(.secondary)
                cancel
            case .waiting:
                ProgressView("Starting over…")
                cancel
            case .finished(let file):
                finished(file)
            case .idle, .failed:
                EmptyView()
            }
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.center)
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var cancel: some View {
        Button("Cancel", role: .cancel) { model.cancel() }.buttonStyle(.bordered).controlSize(.large)
    }

    @ViewBuilder private func finished(_ file: URL) -> some View {
        Label("The video is ready", systemImage: "checkmark.circle.fill").font(.title3.weight(.semibold))
        ShareLink(item: file, preview: SharePreview(model.fileName)) { wide("Share", "square.and.arrow.up") }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(Theme.onAccent)
            .accessibilityIdentifier("share-video")
        Button { Task { await model.save() } } label: {
            model.saving == .saved ? wide("Saved to Photos", "checkmark") : wide("Save to Photos", "photo.badge.arrow.down")
        }
        .buttonStyle(.bordered)
        .disabled(model.saving == .saving || model.saving == .saved)
        .accessibilityIdentifier("save-video")
        switch model.saving {
        case .noAccess:
            Text("Allow the app to add to Photos in Settings, or use Share.").font(.footnote)
            Button("Open Settings") {
                if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
            }
        case .failed(let reason):
            Text("The video couldn't be saved: \(reason)").font(.footnote)
        case .notSaved, .saving, .saved:
            EmptyView()
        }
        Button("Change the settings") { model.cancel() }.frame(minHeight: 44).disabled(model.isBusy)
    }

    private func wide(_ title: LocalizedStringKey, _ image: String) -> some View {
        Label(title, systemImage: image).font(.headline).frame(maxWidth: 400, minHeight: 44)
    }
}

/// Written when it is shared, so that it is never out of date.
struct ShotTableFile: Transferable {
    let run: OverlayRun
    let hasDate: Bool
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { Data(ShotTable.csv(for: $0.run, withDate: $0.hasDate).utf8) }
            .suggestedFileName { "\($0.name).csv" }
    }
}
