import SwiftUI

/// The preview over the whole screen, with nothing else than what is needed to play it. It is the same player as in the
/// small picture, so it goes on from where that one was.
struct FullScreenVideo: View {
    let playback: Playback
    let range: ClosedRange<Double>
    /// With a button for it, where the user can choose.
    var showsOverlay: Binding<Bool>?
    @State private var hasControls = true
    /// Touching the controls gives them more time.
    @State private var touches = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityVoiceOverEnabled) private var hasVoiceOver

    private struct Waiting: Equatable {
        let isPlaying: Bool, hasControls: Bool, touches: Int
    }

    var body: some View {
        VideoPicture(playback: playback, isFullScreen: true)
            .contentShape(.rect)
            .onTapGesture { withAnimation { hasControls.toggle() } }
            .accessibilityElement()
            .accessibilityLabel("Video")
            // Voice Control and Switch Control can't tap the picture itself, so this brings the controls back too.
            .accessibilityAction {
                playback.toggle()
                hasControls = true
            }
            .accessibilityAction(.escape) { dismiss() }
            .accessibilityIdentifier("full-screen-video")
            // Last, so that a tap at the edge also counts.
            .ignoresSafeArea()
            .overlay { if hasControls || hasVoiceOver { controls.transition(.opacity) } }
            .background(.black)
            .statusBarHidden()
            .persistentSystemOverlays(.hidden)
            .task(id: Waiting(isPlaying: playback.isPlaying, hasControls: hasControls, touches: touches)) {
                guard playback.isPlaying, hasControls else { return }
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { withAnimation { hasControls = false } }
            }
    }

    private var controls: some View {
        VStack {
            HStack {
                button("Close", image: "xmark") { dismiss() }.accessibilityIdentifier("full-screen-close")
                Spacer()
                if let showsOverlay {
                    button("Show the overlay", image: showsOverlay.wrappedValue ? "text.below.photo.fill" : "text.below.photo") {
                        touches += 1
                        showsOverlay.wrappedValue.toggle()
                    }
                    .accessibilityValue(showsOverlay.wrappedValue ? Text("On") : Text("Off"))
                    .accessibilityIdentifier("full-screen-overlay")
                }
            }
            Spacer()
            HStack(spacing: 12) {
                button(playback.isPlaying ? "Pause" : "Play", image: playback.isPlaying ? "pause.fill" : "play.fill") {
                    touches += 1
                    playback.toggle()
                }
                .accessibilityIdentifier("full-screen-play")
                Slider(value: Binding { min(max(playback.seconds, range.lowerBound), range.upperBound) } set: { seconds in
                    touches += 1
                    playback.pause()
                    playback.seek(to: seconds)
                }, in: range) { Text("Place in the video") }
                    .accessibilityIdentifier("full-screen-place")
            }
        }
        .padding()
    }

    /// Readable on any video.
    private func button(_ title: LocalizedStringKey, image: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: image)
                .labelStyle(.iconOnly)
                .font(.title3.weight(.semibold))
                .frame(width: 48, height: 48)
                .background(.black.opacity(0.55), in: .circle)
                .contentShape(.circle)
        }
        .foregroundStyle(.white)
    }
}

struct FullScreenButton: View {
    let playback: Playback
    var isOnPicture = false

    /// Readable on any video, and larger to touch than to look at. Inside the button, because only its label can be tapped.
    private struct OnPicture: ViewModifier {
        let isActive: Bool

        func body(content: Content) -> some View {
            if isActive {
                content
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(.black.opacity(0.55), in: .circle)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            } else {
                content
            }
        }
    }

    var body: some View {
        Button { playback.isFullScreen = true } label: {
            Label("Full screen", systemImage: "arrow.up.left.and.arrow.down.right")
                .labelStyle(.iconOnly)
                .modifier(OnPicture(isActive: isOnPicture))
        }
        .accessibilityIdentifier("full-screen")
    }
}

extension View {
    /// Opens when `FullScreenButton` is tapped.
    func fullScreenVideo(_ playback: Playback, range: ClosedRange<Double>) -> some View {
        @Bindable var playback = playback
        return fullScreenCover(isPresented: $playback.isFullScreen) { FullScreenVideo(playback: playback, range: range) }
    }

    /// In the corner of a small picture.
    func fullScreenButton(_ playback: Playback) -> some View {
        overlay(alignment: .bottomTrailing) {
            FullScreenButton(playback: playback, isOnPicture: true)
        }
    }
}
