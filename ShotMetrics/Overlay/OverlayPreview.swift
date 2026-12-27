import ShotMetricsCore
import SwiftUI

extension View {
    /// Keeps the player showing what an export with these settings would.
    func previews(_ model: EditorModel, with settings: ExportSettings, in playback: Playback) -> some View {
        modifier(OverlayPreview(model: model, playback: playback, settings: settings))
    }

    func saveErrorAlert(_ model: EditorModel) -> some View {
        alert(
            "Your change couldn't be saved",
            isPresented: Binding { model.saveError != nil } set: { if !$0 { model.saveError = nil } },
            presenting: model.saveError
        ) { _ in
            Button("OK") {}
        } message: { Text(verbatim: $0.localizedDescription) }
    }
}

private struct OverlayPreview: ViewModifier {
    let model: EditorModel
    let playback: Playback
    let settings: ExportSettings

    /// Everything that changes the picture.
    private struct Shown: Equatable {
        let run: OverlayRun
        let template: OverlayTemplate
        let settings: ExportSettings
        let video: URL?
    }

    func body(content: Content) -> some View {
        let shown = Shown(run: model.run, template: model.template, settings: settings, video: model.source == nil ? nil : model.video)
        content.onChange(of: shown, initial: true) {
            playback.composition = model.preview(settings)
        }
    }
}
