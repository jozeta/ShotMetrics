import AVFoundation
import Foundation
import ShotMetricsCore
import ShotMetricsMedia
import Testing
@testable import ShotMetrics

/// Sound in slow motion has to end exactly when the pictures do, or every shot after it is heard at the wrong time.
struct SlowSoundTests {
    private let sample = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Fixtures/Synthetic/sample.mov")

    private func cut(sound: VideoEffects.Sound) async throws -> VideoCut {
        let original = try await VideoSource(sample)
        var effects = VideoEffects()
        effects.slowing = .part
        // Between the second and the third shot, which are at 2.75 and 3.60 s.
        effects.part = 3.0...3.4
        effects.speed = 0.25
        let map = try #require(effects.timeMap(for: 0...original.duration, moments: []))
        return try await VideoCut.make(original, map, sound: sound)
    }

    /// Many at once, because the system's own way to stretch sound only went wrong when the phone had much to do.
    @Test(arguments: VideoEffects.Sound.allCases) func shotsAreInPlaceAlsoWhenThePhoneIsBusy(sound: VideoEffects.Sound) async throws {
        let source = try await cut(sound: sound).source
        let heard = try await withThrowingTaskGroup(of: [Double].self) { group in
            for _ in 0..<40 {
                group.addTask { try await withTaskExecutorPreference(WaitingQueue()) { try await Self.shots(in: source) } }
            }
            return try await group.reduce(into: [[Double]]()) { $0.append($1) }
        }
        #expect(heard.count == 40)
        let wrong = heard.filter { shots in
            shots.count != 4 || !zip(shots, [2.5, 2.75, 4.8, 5.05]).allSatisfy { abs($0 - $1) < 0.005 }
        }
        #expect(wrong.isEmpty, "\(wrong.count) of 40, such as \(wrong.first ?? [])")
    }

    @Test func theFilesAreRemovedWithTheVideo() async throws {
        var made: VideoCut? = try await cut(sound: .slowed)
        let folder = try #require(made?.source.files?.folder)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 1)
        made = nil
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func whatAnEarlierLaunchLeftIsRemoved() throws {
        let folder = URL.temporaryDirectory.appending(path: "LeftoverTests-\(UUID())"), files = FileManager.default
        defer { try? files.removeItem(at: folder) }
        let names = ["Exports", "SlowSound-1", "\(UUID()).mov", "Something else.mov"]
        for name in names { try files.createDirectory(at: folder.appending(path: name), withIntermediateDirectories: true) }
        TemporaryFiles.removeLeftovers(in: folder)
        #expect(try files.contentsOfDirectory(atPath: folder.path) == ["Something else.mov"])
    }

    @Test func everySampleIsWhereItShouldBe() {
        // A straight line stays one, however the sound is divided into pieces.
        var stretch = SoundStretch(channels: 1, speed: 0.25, frames: 400)
        var result = stretch.add((0..<37).map(Float.init)) + stretch.add((37..<100).map(Float.init))
        result += stretch.finish()
        #expect(result.count == 400)
        // The ends lean on samples that aren't there.
        #expect((8..<384).allSatisfy { abs(result[$0] - Float($0) / 4) < 0.001 })
    }

    @Test func soundThatIsTooShortEndsInSilence() {
        var stretch = SoundStretch(channels: 2, speed: 0.5, frames: 100)
        let result = stretch.add([1, -1, 1, -1]) + stretch.finish()
        #expect(result.count == 200 && result[0] == 1 && result[1] == -1 && result.last == 0)
    }

    /// Where a loud sound starts after a quiet moment, counted in samples.
    private static func shots(in source: VideoSource) async throws -> [Double] {
        let reader = try AVAssetReader(asset: source.asset)
        let output = AVAssetReaderAudioMixOutput(audioTracks: try await source.asset.loadTracks(withMediaType: .audio), audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVNumberOfChannelsKey: 1, AVSampleRateKey: 48_000, AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false
        ])
        reader.add(output)
        guard reader.startReading() else { throw CocoaError(.fileReadUnknown) }
        var found: [Double] = [], count = 0, quiet = 48_000
        while let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            for value in try block.dataBytes().withUnsafeBytes({ Array($0.bindMemory(to: Int16.self)) }) {
                if value.magnitude > 8_000 {
                    if quiet > 4_800 { found.append(Double(count) / 48_000) }
                    quiet = 0
                } else {
                    quiet += 1
                }
                count += 1
            }
        }
        guard reader.status == .completed else { throw reader.error ?? CocoaError(.fileReadUnknown) }
        return found
    }
}
