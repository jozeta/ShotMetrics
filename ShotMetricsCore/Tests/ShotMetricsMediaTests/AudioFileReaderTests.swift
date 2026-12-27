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
        try await writeMovie(run.audio, to: url, startingAt: 0, fragmentSeconds: 1)
        try await expectShots(detectedSeconds(in: url), at: run.shotSeconds, within: 0.002)
    }

    @Test func countsFromTheAssetStartWhenTheSoundStartsLater() async throws {
        let url = folder.appending(path: "late.mov")
        try await writeMovie(run.audio, to: url, startingAt: 0.5, fragmentSeconds: nil)
        try await expectShots(detectedSeconds(in: url), at: run.shotSeconds.map { $0 + 0.5 }, within: 0.002)
    }

    @Test func compressedSoundIsNotShiftedByItsStartPadding() async throws {
        let url = folder.appending(path: "compressed.m4a")
        try writeCompressed(run.audio, to: url)
        try await expectShots(detectedSeconds(in: url), at: run.shotSeconds, within: 0.004)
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
        try await writeMovie(run.audio, to: url, startingAt: 0, fragmentSeconds: nil)
        await #expect(throws: AudioFileReader.ReadingError.tooLong(maximumSeconds: 2)) {
            try await AudioFileReader(maximumSeconds: 2).readAudio(from: url)
        }
    }

    // MARK: Writing test files

    private func writeCompressed(_ audio: MonoAudio, to url: URL) throws {
        let rate = Double(audio.timeline.sampleRate)
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1
        ])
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

    private func writeMovie(
        _ audio: MonoAudio, to url: URL, startingAt offset: Double, fragmentSeconds: Double?
    ) async throws {
        let rate = audio.timeline.sampleRate
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        if let fragmentSeconds {
            writer.movieFragmentInterval = CMTime(seconds: fragmentSeconds, preferredTimescale: 600)
        }
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ])
        writer.add(input)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        var start = 0
        while start < audio.samples.count {
            guard input.isReadyForMoreMediaData else {
                try await Task.sleep(for: .milliseconds(5))
                continue
            }
            let end = min(start + 4_800, audio.samples.count)
            let time = CMTime(value: CMTimeValue(start) + CMTimeValue(offset * Double(rate)), timescale: CMTimeScale(rate))
            #expect(input.append(try sampleBuffer(Array(audio.samples[start..<end]), rate: rate, at: time)))
            start = end
        }
        input.markAsFinished()
        await writer.finishWriting()
        #expect(writer.status == .completed)
    }

    private func sampleBuffer(_ samples: [Float], rate: Int, at time: CMTime) throws -> CMSampleBuffer {
        let description = AudioStreamBasicDescription(
            mSampleRate: Double(rate), mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: 4,
            mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0
        )
        let format = try CMFormatDescription(audioStreamBasicDescription: description)
        let data = samples.withUnsafeBytes { Data($0) }
        let block = try CMBlockBuffer(length: data.count)
        try data.withUnsafeBytes { try block.replaceDataBytes(with: $0) }
        return try CMSampleBuffer(
            dataBuffer: block, formatDescription: format, numSamples: samples.count, presentationTimeStamp: time,
            packetDescriptions: []
        )
    }
}
