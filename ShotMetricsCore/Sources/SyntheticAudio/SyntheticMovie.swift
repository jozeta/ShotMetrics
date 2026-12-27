import AVFoundation
import ShotMetricsCore

/// Writes movie files with known sound, for tests.
public struct SyntheticMovie: Sendable {
    public enum Sound: Sendable {
        case none, uncompressed, compressed
    }

    public var sound = Sound.uncompressed
    /// A small grey picture with an uneven frame rate, as phones record.
    public var hasPicture = true
    public var soundStartsAt = 0.0
    /// Writes the file in pieces, so that it can be read even if the recording is cut off.
    public var fragmentSeconds: Double?

    public init() {}

    /// - Parameter cutOffCopy: where to put a copy of the file as it is just before it is finished, which is what
    ///   a crash would leave behind.
    public func write(_ audio: MonoAudio, to url: URL, cutOffCopy: URL? = nil) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        if let fragmentSeconds {
            writer.movieFragmentInterval = CMTime(seconds: fragmentSeconds, preferredTimescale: 600)
        }
        var tracks: [any Track] = []
        if sound != .none {
            tracks.append(SoundTrack(audio: audio, startsAt: soundStartsAt, isCompressed: sound == .compressed))
        }
        if hasPicture {
            tracks.append(PictureTrack(durationSeconds: audio.durationSeconds + soundStartsAt))
        }
        tracks.forEach { writer.add($0.input) }
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)

        try await Self.append(tracks, to: writer)
        if let cutOffCopy {
            // Fragments are written in the background.
            try await Task.sleep(for: .milliseconds(300))
            try FileManager.default.copyItem(at: url, to: cutOffCopy)
        }
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    }

    private static func append(_ tracks: [any Track], to writer: AVAssetWriter) async throws {
        let deadline = ContinuousClock.now + .seconds(20)
        while tracks.contains(where: { !$0.isDone }) {
            // A test should fail, not hang.
            guard ContinuousClock.now < deadline else { throw CocoaError(.fileWriteUnknown) }
            // The writer wants the tracks to keep pace, so the one furthest behind goes first.
            let ready = tracks.filter { !$0.isDone && $0.input.isReadyForMoreMediaData }
            guard let next = ready.min(by: { $0.nextSeconds < $1.nextSeconds }) else {
                try await Task.sleep(for: .milliseconds(2))
                continue
            }
            guard try next.appendNext() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            // Otherwise the writer keeps the other track waiting for more of this one.
            if next.isDone {
                next.input.markAsFinished()
            }
        }
    }
}

private protocol Track: AnyObject {
    var input: AVAssetWriterInput { get }
    var nextSeconds: Double { get }
    var isDone: Bool { get }
    func appendNext() throws -> Bool
}

private final class SoundTrack: Track {
    let input: AVAssetWriterInput
    private let audio: MonoAudio
    private let startsAt: Double
    private var nextSample = 0

    init(audio: MonoAudio, startsAt: Double, isCompressed: Bool) {
        self.audio = audio
        self.startsAt = startsAt
        var settings: [String: Any] = [AVSampleRateKey: audio.timeline.sampleRate, AVNumberOfChannelsKey: 1]
        if isCompressed {
            settings[AVFormatIDKey] = kAudioFormatMPEG4AAC
        } else {
            settings[AVFormatIDKey] = kAudioFormatLinearPCM
            settings[AVLinearPCMBitDepthKey] = 16
            settings[AVLinearPCMIsFloatKey] = false
            settings[AVLinearPCMIsBigEndianKey] = false
            settings[AVLinearPCMIsNonInterleaved] = false
        }
        input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
    }

    var nextSeconds: Double { startsAt + Double(nextSample) / Double(audio.timeline.sampleRate) }
    var isDone: Bool { nextSample >= audio.samples.count }

    func appendNext() throws -> Bool {
        let rate = audio.timeline.sampleRate
        let samples = Array(audio.samples[nextSample..<min(nextSample + 4_800, audio.samples.count)])
        let format = try CMFormatDescription(audioStreamBasicDescription: AudioStreamBasicDescription(
            mSampleRate: Double(rate), mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: 4,
            mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0
        ))
        let block = try CMBlockBuffer(length: samples.count * 4)
        try samples.withUnsafeBytes { try block.replaceDataBytes(with: $0) }
        let start = CMTimeValue(startsAt * Double(rate)) + CMTimeValue(nextSample)
        let buffer = try CMSampleBuffer(
            dataBuffer: block, formatDescription: format, numSamples: samples.count,
            presentationTimeStamp: CMTime(value: start, timescale: CMTimeScale(rate)), packetDescriptions: []
        )
        nextSample += samples.count
        return input.append(buffer)
    }
}

private final class PictureTrack: Track {
    private static let side = 64
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: side, AVVideoHeightKey: side
    ])
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let durationSeconds: Double
    private var nextFrame = 0
    /// In 1/600 s.
    private var nextTime: CMTimeValue = 0

    init(durationSeconds: Double) {
        self.durationSeconds = durationSeconds
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input)
    }

    var nextSeconds: Double { Double(nextTime) / 600 }
    var isDone: Bool { nextSeconds >= durationSeconds }

    func appendNext() throws -> Bool {
        var created: CVPixelBuffer?
        CVPixelBufferCreate(nil, Self.side, Self.side, kCVPixelFormatType_32BGRA, nil, &created)
        guard let picture = created else { throw CocoaError(.fileWriteUnknown) }
        CVPixelBufferLockBaseAddress(picture, [])
        if let bytes = CVPixelBufferGetBaseAddress(picture) {
            memset(bytes, Int32(60 + nextFrame % 60), CVPixelBufferGetBytesPerRow(picture) * Self.side)
        }
        CVPixelBufferUnlockBaseAddress(picture, [])
        let time = CMTime(value: nextTime, timescale: 600)
        nextFrame += 1
        nextTime += nextFrame.isMultiple(of: 3) ? 40 : 20
        return adaptor.append(picture, withPresentationTime: time)
    }
}
