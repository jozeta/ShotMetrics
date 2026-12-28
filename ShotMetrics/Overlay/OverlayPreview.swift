import ShotMetricsCore
import SwiftUI

extension View {
    /// Keeps the player showing what an export with these settings would.
    func previews(
        _ model: any VideoProject, with settings: ExportSettings, cut: VideoCut? = nil, isMarked: Bool = false, in playback: Playback
    ) -> some View {
        modifier(OverlayPreview(model: model, playback: playback, settings: settings, cut: cut, isMarked: isMarked))
    }

    func saveErrorAlert(_ model: any VideoProject) -> some View {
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
    let model: any VideoProject
    let playback: Playback
    let settings: ExportSettings
    let cut: VideoCut?
    let isMarked: Bool

    /// Everything that changes the picture.
    private struct Shown: Equatable {
        let subject: OverlayPainting.Subject
        let template: OverlayTemplate
        let sketches: [Sketch]
        let layout: FrameLayout
        let settings: ExportSettings
        let video: ObjectIdentifier?
        let isMarked: Bool
    }

    func body(content: Content) -> some View {
        let shown = Shown(
            subject: model.painting.subject, template: model.template, sketches: model.painting.sketches,
            layout: model.previewLayout(for: settings), settings: settings,
            video: (cut?.source ?? model.source).map { ObjectIdentifier($0.asset) }, isMarked: isMarked
        )
        content.onChange(of: shown, initial: true) {
            playback.composition = model.preview(settings, cut: cut, isMarked: isMarked)
        }
    }
}
