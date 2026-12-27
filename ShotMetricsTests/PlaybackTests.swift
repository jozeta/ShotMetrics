import AVFoundation
import Testing
@testable import ShotMetrics

@MainActor
struct PlaybackTests {
    private let sample = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Fixtures/Synthetic/sample.mov")

    private func playing(_ clip: Playback.Clip) -> Playback {
        let playback = Playback()
        playback.open(sample)
        playback.seek(to: 1.5)
        playback.clip = clip
        playback.play()
        return playback
    }

    /// Near the end the player stops by itself, which must not end the loop.
    @Test func aLoopAtTheEndOfTheVideoGoesOn() async throws {
        let duration = try await AVURLAsset(url: sample).load(.duration).seconds
        let playback = Playback()
        playback.open(sample)
        playback.loop = (duration - 0.4)...duration
        playback.play()
        var rounds = 0, previous = 0.0
        for _ in 0..<400 where rounds < 3 {
            try await Task.sleep(for: .milliseconds(10))
            if playback.seconds < previous - 0.2 { rounds += 1 }
            previous = playback.seconds
        }
        #expect(rounds == 3)
        #expect(playback.isPlaying)
        playback.close()
    }

    @Test func playsFromBeforeTheShotAndStopsAfterIt() async throws {
        let playback = playing(.init(range: 1.0...1.6, repeats: false))
        defer { playback.close() }
        #expect(playback.seconds == 1)
        for _ in 0..<2_000 where playback.isPlaying { try await Task.sleep(for: .milliseconds(10)) }
        // A busy computer notices the end late, but long before the end of the video.
        #expect(!playback.isPlaying && (1.6..<3).contains(playback.seconds))
        // Once more, from before the shot.
        playback.play()
        #expect(playback.seconds == 1)
    }

    @Test func pausingAroundTheShotGoesOnFromThere() async throws {
        // Slow and long, so that a busy computer can't reach the end before it is paused.
        let playback = playing(.init(range: 1.0...3.5, repeats: false))
        defer { playback.close() }
        playback.speed = 0.25
        for _ in 0..<2_000 where playback.seconds == 1 { try await Task.sleep(for: .milliseconds(10)) }
        playback.pause()
        let place = playback.seconds
        playback.play()
        #expect(place > 1 && place < 3.4 && playback.seconds == place)
    }

    @Test func playsAroundTheShotAgainAndAgain() async throws {
        let playback = playing(.init(range: 1.0...1.4, repeats: true))
        defer { playback.close() }
        var rounds = 0, previous = 0.0
        for _ in 0..<600 where rounds < 2 {
            try await Task.sleep(for: .milliseconds(10))
            if playback.seconds < previous - 0.2 { rounds += 1 }
            previous = playback.seconds
        }
        #expect(rounds == 2 && playback.isPlaying)
    }

    /// Somebody who moves to another place wants to play from there.
    @Test func movingToAnotherPlaceLeavesTheShot() async throws {
        let playback = playing(.init(range: 1.0...1.6, repeats: false))
        defer { playback.close() }
        playback.pause()
        playback.seek(to: 0.3)
        playback.play()
        #expect(playback.clip == nil && playback.seconds == 0.3)
    }
}
