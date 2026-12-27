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
        .previews(model.editor, with: shownSettings, in: playback)
        .fullScreenVideo(playback, range: model.editor.shownRange)
        .saveErrorAlert(model.editor)
        .sheet(isPresented: $isShowingResult) { ResultPictureView(editor: model.editor, name: model.fileName) }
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
        guard let video = model.editor.video else { return }
        playback.trim = model.editor.document.trim
        playback.open(video)
        let first = model.editor.document.markers.shots.first
        playback.seek(to: first.map { model.editor.seconds(of: $0.marker.position) + 0.3 } ?? model.editor.shownRange.lowerBound)
    }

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
                    Picker("Made for", selection: Binding { model.settings.preset } set: { model.settings.use($0) }) {
                        Text("Messaging").tag(ExportSettings.Preset.messaging)
                        Text("Instagram and TikTok").tag(ExportSettings.Preset.social)
                        Text("YouTube").tag(ExportSettings.Preset.youTube)
                    }
                    Toggle("Overlay", isOn: $model.settings.hasOverlay)
                }
                shape
                quality
                Section {
                    Toggle("Include date and place", isOn: $model.settings.keepsDateAndPlace)
                } footer: {
                    if model.settings.hasOverlay, model.editor.template.showsDate {
                        Text("The overlay shows the date in the picture, whatever is chosen here.")
                    } else {
                        Text("Off, the video says nothing about when, where or with what phone it was filmed.")
                    }
                }
                Section {
                    Button("Share the result as a picture", systemImage: "photo") {
                        playback.pause()
                        isShowingResult = true
                    }
                    .disabled(model.editor.run.isEmpty)
                    .accessibilityIdentifier("result")
                    ShareLink(item: ShotTableFile(run: model.editor.run, name: model.fileName), preview: SharePreview(model.fileName)) {
                        Label("Share the shots as a table (CSV)", systemImage: "tablecells")
                    }
                }
            }
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) { exportButton }
    }

    private var shape: some View {
        Section {
            Picker("Shape", selection: $model.settings.aspect) {
                ForEach(ExportSettings.Aspect.allCases, id: \.self) { $0.title.tag($0) }
            }
            if model.settings.aspect != .original {
                Picker("Picture", selection: $model.settings.fills) {
                    Text("Fill and crop").tag(true)
                    Text("Show everything").tag(false)
                }
                .pickerStyle(.segmented)
                if model.settings.fills {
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
            Picker("Resolution", selection: $model.settings.resolution) {
                Text(verbatim: "720p").tag(ExportSettings.Resolution.hd720)
                Text(verbatim: "1080p").tag(ExportSettings.Resolution.fullHD)
                Text(verbatim: "4K").tag(ExportSettings.Resolution.ultraHD)
            }
            Picker("Format", selection: $model.settings.codec) {
                Text("H.264, plays everywhere").tag(ExportSettings.Codec.h264)
                Text("HEVC, smaller files").tag(ExportSettings.Codec.hevc)
            }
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
            Button {
                playback.pause()
                model.start()
            } label: {
                Text("Export video").font(.headline).frame(maxWidth: 400, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(Theme.onAccent)
            .accessibilityIdentifier("export-video")
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(Theme.background)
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
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { Data(ShotTable.csv(for: $0.run).utf8) }
            .suggestedFileName { "\($0.name).csv" }
    }
}
