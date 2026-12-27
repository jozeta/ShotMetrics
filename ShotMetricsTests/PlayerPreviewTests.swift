import AVFoundation
import ShotMetricsCore
import Testing
@testable import ShotMetrics

/// What the player really shows, as opposed to the frame grabber.
@MainActor
struct PlayerPreviewTests {
    nonisolated private static var isSimulator: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        false
        #endif
    }

    private let sample = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Fixtures/Synthetic/sample.mov")

    private func composition(_ source: VideoSource, text: String) -> AVVideoComposition {
        var element = OverlayElement(kind: .text, placement: .init(x: 0.5, y: 0.5, size: 0.5))
        element.text = text
        element.style.background = .white
        let painting = OverlayPainting(
            run: OverlayRun(document: .init(), names: .init(), division: nil, decimalSeparator: "."),
            template: OverlayTemplate(name: "", elements: [element]), renderer: OverlayRenderer { _ in nil }
        )
        let layout = FrameLayout(
            sourceWidth: source.size.width, sourceHeight: source.size.height, aspect: .original, fills: true, position: 0.5,
            shortSide: 1_080
        )
        return .overlay(on: source, layout: layout, framesPerSecond: 30, painting: painting)
    }

    /// Brightness of the middle row of the picture that the player has ready.
    private func nextRow(_ output: AVPlayerItemVideoOutput, _ item: AVPlayerItem) async throws -> [UInt8]? {
        for _ in 0..<150 {
            if let buffer = output.copyPixelBuffer(forItemTime: item.currentTime(), itemTimeForDisplay: nil) {
                CVPixelBufferLockBaseAddress(buffer, .readOnly)
                defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
                let row = try #require(CVPixelBufferGetBaseAddress(buffer))
                    .advanced(by: CVPixelBufferGetHeight(buffer) / 2 * CVPixelBufferGetBytesPerRow(buffer))
                return Array(UnsafeRawBufferPointer(start: row, count: CVPixelBufferGetWidth(buffer) * 4))
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        return nil
    }

    /// The simulator's player fails with any composition, also the system's own, so this needs a real iPhone.
    @Test(.enabled(if: !Self.isSimulator)) func aPausedPictureIsRedrawnAfterAnEdit() async throws {
        let source = try await VideoSource(sample)
        let playback = Playback()
        playback.composition = composition(source, text: "I")
        playback.open(sample)
        let item = try #require(playback.player.currentItem)
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        item.add(output)
        playback.seek(to: 2)
        let first = try await nextRow(output, item)
        #expect(item.status == .readyToPlay, "\(String(describing: item.error))")
        try #require(first != nil)
        #expect(first?.contains { $0 > 240 } == true)

        try await Task.sleep(for: .milliseconds(300))
        playback.composition = composition(source, text: "MMMM")
        let second = try await nextRow(output, item)
        try #require(second != nil)
        #expect(second != first)
        playback.close()
    }
}
