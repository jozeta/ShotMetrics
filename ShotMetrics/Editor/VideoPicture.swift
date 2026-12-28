import AVFoundation
import ShotMetricsCore
import SwiftUI

/// The picture only. The controls are the app's own.
struct VideoPicture: View {
    let playback: Playback
    var isFullScreen = false

    var body: some View {
        // A player only shows its picture reliably in one place at a time.
        PlayerPicture(player: playback.isFullScreen == isFullScreen ? playback.player : nil)
            #if targetEnvironment(simulator)
            .overlay { SimulatorPicture(playback: playback) }
            #endif
            .overlay {
                if let problem = playback.problem {
                    Text("The video can't be shown: \(problem.localizedDescription)")
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .padding()
                }
            }
    }
}

private struct PlayerPicture: UIViewRepresentable {
    let player: AVPlayer?

    final class PictureView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer? { layer as? AVPlayerLayer }
    }

    func makeUIView(context: Context) -> PictureView {
        let view = PictureView()
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ view: PictureView, context: Context) {
        if view.playerLayer?.player !== player { view.playerLayer?.player = player }
    }
}

#if targetEnvironment(simulator)
/// Still pictures from the same compositor, because the simulator's player can't show a composition.
private struct SimulatorPicture: View {
    let playback: Playback
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black, ignoresSafeAreaEdges: [])
        .task { await follow() }
    }

    private func follow() async {
        var shown: (composition: AVVideoComposition?, seconds: Double) = (nil, -1)
        while !Task.isCancelled {
            if let asset = playback.player.currentItem?.asset, let composition = playback.composition,
               shown.composition !== composition || shown.seconds != playback.seconds {
                shown = (composition, playback.seconds)
                let grabber = AVAssetImageGenerator(asset: asset)
                grabber.videoComposition = composition
                grabber.requestedTimeToleranceBefore = .zero
                grabber.requestedTimeToleranceAfter = .zero
                image = try? await grabber.image(at: CMTime(seconds: shown.seconds, preferredTimescale: 48_000)).image
            }
            try? await Task.sleep(for: .milliseconds(30))
        }
    }
}
#endif

/// Makes a video as high as it can be with its tools below it.
private struct LargePreview: ViewModifier {
    let ratio: Double
    let tools: Double
    let margin: Double
    @State private var width = 0.0

    func body(content: Content) -> some View {
        content
            .containerRelativeFrame(.vertical) { height, _ in
                CGFloat(PreviewHeight.points(ratio: ratio, width: width, screen: Double(height), tools: tools, margin: margin))
            }
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
    }
}

extension View {
    /// - Parameters:
    ///   - tools: points that are always left below the video.
    ///   - margin: room above and below the picture, for handles that reach outside it.
    func largePreview(ratio: Double, tools: Double, margin: Double = 0) -> some View {
        modifier(LargePreview(ratio: ratio, tools: tools, margin: margin))
    }
}
