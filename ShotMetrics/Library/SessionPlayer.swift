import ShotMetricsCore
import SwiftUI

/// Plays a saved run over the whole screen, with its overlay or without.
struct SessionPlayer: View {
    @State var model: EditorModel
    @State private var playback = Playback()
    @AppStorage("showsOverlayInPlayer") private var showsOverlay = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            switch model.state {
            case .analysing:
                waiting { ProgressView().tint(.white) }
            case .failed(let error):
                waiting {
                    ContentUnavailableView {
                        Label("This video can't be played", systemImage: "video.slash")
                    } description: { Text(verbatim: error.localizedDescription) }
                }
            case .ready:
                FullScreenVideo(playback: playback, range: model.shownRange, showsOverlay: $showsOverlay)
            }
        }
        .preferredColorScheme(.dark)
        .previews(model, with: settings, in: playback)
        .task {
            // The only place where this video is shown.
            playback.isFullScreen = true
            await model.load()
            // Closed while loading: the sound would otherwise start behind the library.
            guard !Task.isCancelled, case .ready = model.state, let video = model.video else { return }
            playback.trim = model.document.trim
            playback.open(video)
            playback.seek(to: model.shownRange.lowerBound)
            playback.play()
        }
        .onDisappear { playback.close() }
        .saveErrorAlert(model)
    }

    private var settings: ExportSettings {
        var settings = model.exportSettings
        settings.aspect = .original
        settings.hasOverlay = showsOverlay
        return settings
    }

    private func waiting(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black)
            .overlay(alignment: .topLeading) {
                Button { dismiss() } label: {
                    Label("Close", systemImage: "xmark").labelStyle(.iconOnly).frame(width: 48, height: 48).contentShape(.rect)
                }
                .foregroundStyle(.white)
                .padding()
            }
    }
}
