import AVFoundation
import Foundation
import ShotMetricsCore
import SyntheticAudio
import Testing
@testable import ShotMetricsMedia

/// Writes real files, reads them back, and checks that sounds are still where they were put.
final class AudioFileReaderTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "AudioFileReaderTests-\(UUID())")

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private let run = SyntheticRun(seed: 3, shotSeconds: [2, 2.2, 3.5])

    private func detectedSeconds(in url: URL) async throws -> [Double] {
        let audio = try await AudioFileReader().readAudio(from: url)
        let detector = SignalShotDetector()
        return detector.pickMarkers(from: detector.analyse(audio), settings: .init()).shots
            .map { audio.timeline.assetSeconds(of: $0.position) }
    }

    private func expectShots(_ detected: [Double], at expected: [Double], within tolerance: Double) {
        #expect(detected.count == expected.count)
        for (found, real) in zip(detected, expected) {
            #expect(abs(found - real) < tolerance, "found \(found), expected \(real)")
        }
    }

    @Test func readsUncompressedSoundFromAMovieWrittenInFragments() async throws {
        let url = folder.appending(path: "recording.mov")
        var movie = SyntheticMovie()
        movie.fragmentSeconds = 1
        try await movie.write(run.audio, to: url)
        try await expectShots(detectedSeconds(in: url), at: run.shotSeconds, within: 0.002)
    }

    @Test func countsFromTheAssetStartWhenTheSoundStartsLater() async throws {
        let url = folder.appending(path: "late.mov")
        var movie = SyntheticMovie()
        movie.soundStartsAt = 0.5
        try await movie.write(run.audio, to: url)
        try await expectShots(detectedSeconds(in: url), at: run.shotSeconds.map { $0 + 0.5 }, within: 0.002)
    }

    @Test func compressedSoundIsNotShiftedByItsStartPadding() async throws {
        let url = folder.appending(path: "compressed.m4a")
        try writeCompressed(run.audio, to: url)
        try await expectShots(detectedSeconds(in: url), at: run.shotSeconds, within: 0.004)
    }

    @Test func aRecordingThatWasCutOffIsReadableUpToItsLastFragment() async throws {
        let cutOff = folder.appending(path: "cutoff.mov")
        var movie = SyntheticMovie()
        movie.fragmentSeconds = 0.5
        try await movie.write(run.audio, to: folder.appending(path: "whole.mov"), cutOffCopy: cutOff)
        let audio = try await AudioFileReader().readAudio(from: cutOff)
        #expect(audio.durationSeconds > run.audio.durationSeconds - 1.5)
        try await expectShots(detectedSeconds(in: cutOff), at: run.shotSeconds, within: 0.002)
    }

    /// Reading waits for the sound, which must not take the threads that all tasks share. With as many files as threads, nothing would
    /// be left to do the work that they wait for.
    @Test func manyFilesCanBeReadAtTheSameTime() async throws {
        let url = folder.appending(path: "compressed.m4a"), length = run.audio.samples.count
        try writeCompressed(run.audio, to: url)
        try await withThrowingTaskGroup(of: Int.self) { group in
            for _ in 0..<(ProcessInfo.processInfo.activeProcessorCount * 4) {
                group.addTask { try await AudioFileReader().readAudio(from: url).samples.count }
            }
            for try await count in group { #expect(abs(count - length) < 5_000) }
        }
    }

    @Test func reportsFilesItCannotUse() async throws {
        let text = folder.appending(path: "notes.mov")
        try Data("this is not a movie".utf8).write(to: text)
        await #expect(throws: AudioFileReader.ReadingError.self) { try await AudioFileReader().readAudio(from: text) }
        let missing = folder.appending(path: "missing.mov")
        await #expect(throws: AudioFileReader.ReadingError.self) { try await AudioFileReader().readAudio(from: missing) }
    }

    @Test func refusesRecordingsThatWouldFillTheMemory() async throws {
        let url = folder.appending(path: "long.mov")
        try await SyntheticMovie().write(run.audio, to: url)
        await #expect(throws: AudioFileReader.ReadingError.tooLong(maximumSeconds: 2)) {
            try await AudioFileReader(maximumSeconds: 2).readAudio(from: url)
        }
    }

    /// Times come from the file, and converting an absurd one to a whole number would crash.
    @Test func refusesAbsurdTimes() {
        let reader = AudioFileReader()
        for time in [Double.nan, .infinity, 1e19, -1e19] {
            #expect(throws: AudioFileReader.ReadingError.unreadable) {
                try reader.sampleOffset(of: time, from: 0, sampleRate: 48_000)
            }
        }
        #expect(throws: AudioFileReader.ReadingError.tooLong(maximumSeconds: 1_200)) {
            try reader.sampleOffset(of: 1_300, from: 0, sampleRate: 48_000)
        }
    }

    /// Twenty minutes at the highest rates would not fit in a phone's memory.
    @Test func highSampleRatesAreReducedWithoutMovingTheShots() async throws {
        let fast = SyntheticRun(seed: 3, sampleRate: 96_000, shotSeconds: [2, 2.2, 3.5])
        let url = folder.appending(path: "fast.wav")
        try writeUncompressed(fast.audio, to: url)
        let audio = try await AudioFileReader().readAudio(from: url)
        #expect(audio.timeline.sampleRate == 48_000)
        try await expectShots(detectedSeconds(in: url), at: fast.shotSeconds, within: 0.002)
    }

    // MARK: Writing test files

    private func writeUncompressed(_ audio: MonoAudio, to url: URL) throws {
        try write(audio, to: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: audio.timeline.sampleRate,
            AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16
        ])
    }

    private func writeCompressed(_ audio: MonoAudio, to url: URL) throws {
        try write(audio, to: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: audio.timeline.sampleRate, AVNumberOfChannelsKey: 1
        ])
    }

    private func write(_ audio: MonoAudio, to url: URL, settings: [String: Any]) throws {
        let rate = Double(audio.timeline.sampleRate)
        let file = try AVAudioFile(forWriting: url, settings: settings)
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let buffer = try #require(AVAudioPCMBuffer(
            pcmFormat: format, frameCapacity: AVAudioFrameCount(audio.samples.count)
        ))
        buffer.frameLength = buffer.frameCapacity
        let channel = try #require(buffer.floatChannelData?[0])
        for (index, sample) in audio.samples.enumerated() {
            channel[index] = sample
        }
        try file.write(from: buffer)
    }
}
