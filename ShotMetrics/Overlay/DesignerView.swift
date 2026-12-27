import ShotMetricsCore
import SwiftUI

/// Designs the overlay on the video itself. Below it are the elements, or the settings of the selected one.
struct DesignerView: View {
    @State var model: DesignerModel
    @State private var playback = Playback()
    @State private var isChoosingTemplate = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var heightClass

    var body: some View {
        NavigationStack {
            Group {
                if heightClass == .compact {
                    HStack(spacing: 0) {
                        VStack(spacing: 0) {
                            canvas
                            controls
                        }
                        panel.frame(maxWidth: 380)
                    }
                } else {
                    VStack(spacing: 0) {
                        canvas
                        controls
                        panel.containerRelativeFrame(.vertical) { height, _ in height * 0.42 }
                    }
                }
            }
            .background(Theme.background)
            .navigationTitle("Overlay")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .previews(model.editor, with: shownSettings, in: playback)
        .fullScreenVideo(playback, range: model.editor.shownRange)
        .onAppear(perform: open)
        .onDisappear {
            model.savePending()
            playback.close()
        }
        .saveErrorAlert(model.editor)
        .sheet(isPresented: $isChoosingTemplate) { TemplatePicker(model: model) }
    }

    /// The overlay is what this screen is about, also when it is left out of the export.
    private var shownSettings: ExportSettings {
        var settings = model.settings
        settings.hasOverlay = true
        return settings
    }

    private func open() {
        guard let video = model.editor.video else { return }
        playback.trim = model.editor.document.trim
        playback.open(video)
        // Soon after a shot, most elements have something to show.
        let markers = model.editor.document.markers
        let position = markers.shots.first?.marker.position ?? markers.beep?.position
        playback.seek(to: position.map { model.editor.seconds(of: $0) + 0.3 } ?? model.editor.shownRange.lowerBound)
    }

    private var canvas: some View {
        DesignerCanvas(model: model, playback: playback)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var controls: some View {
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
            Toggle("Show safe area", systemImage: "rectangle.inset.filled", isOn: $model.showsSafeArea)
                .toggleStyle(.button)
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
            Menu {
                Picker("Shape", selection: $model.settings.aspect) {
                    ForEach(ExportSettings.Aspect.allCases, id: \.self) { $0.title.tag($0) }
                }
            } label: {
                model.settings.aspect.title.lineLimit(1).fixedSize().frame(minWidth: 60, minHeight: 44).contentShape(.rect)
            }
            .accessibilityLabel("Shape")
            .accessibilityValue(model.settings.aspect.title)
            .accessibilityIdentifier("shape")
        }
        .padding(.horizontal, 12)
    }

    @ViewBuilder private var panel: some View {
        if let element = model.selected {
            ElementInspector(model: model, element: element, isVisible: model.isVisible(element.id, at: playback.seconds))
                // Text being typed belongs to one element.
                .id(element.id)
        } else {
            ElementList(model: model, isChoosingTemplate: $isChoosingTemplate)
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarLeading) {
            Button("Undo", systemImage: "arrow.uturn.backward") { model.undo() }.disabled(!model.canUndo)
            Button("Redo", systemImage: "arrow.uturn.forward") { model.redo() }.disabled(!model.canRedo)
        }
        ToolbarItem(placement: .topBarTrailing) { FullScreenButton(playback: playback) }
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
    }
}
