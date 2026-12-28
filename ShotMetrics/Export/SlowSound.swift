import AVFoundation

/// Files that a video is made from, removed when nothing uses the video any more.
final class TemporaryFiles: Sendable {
    let folder = URL.temporaryDirectory.appending(path: "SlowSound-\(UUID())")

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

    /// What an earlier launch didn't get to remove. Only for the start of the app, when nothing is being imported or exported.
    static func removeLeftovers(in folder: URL = .temporaryDirectory) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files {
            let name = file.deletingPathExtension().lastPathComponent
            // Videos on their way into the library are named with an ID.
            guard name == "Exports" || name.hasPrefix("SlowSound-") || UUID(uuidString: name) != nil else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    deinit { try? FileManager.default.removeItem(at: folder) }
}

/// Stretches sound the way a slow recording sounds, deeper as it gets slower, into an exact number of samples.
struct SoundStretch {
    private let channels: Int
    private let speed: Double
    private let frames: Int
    private var made = 0
    /// Sound that is still needed, and how many frames came before it.
    private var kept: [Float] = []
    private var dropped = 0

    init(channels: Int, speed: Double, frames: Int) {
        self.channels = channels
        self.speed = speed
        self.frames = frames
    }

    /// - Parameter sound: the next samples, with the channels after each other for every moment.
    mutating func add(_ sound: [Float]) -> [Float] {
        kept += sound
        return make(isLast: false)
    }

    /// What is left, with silence for sound that never came.
    mutating func finish() -> [Float] { make(isLast: true) }

    private mutating func make(isLast: Bool) -> [Float] {
        let available = dropped + kept.count / channels
        var result: [Float] = []
        while made < frames {
            let place = Double(made) * speed, frame = Int(place)
            // Two samples on each side make a smooth curve.
            guard isLast || frame + 2 < available else { break }
            let part = Float(place - Double(frame))
            for channel in 0..<channels {
                result.append(Self.curve(
                    sample(frame - 1, channel), sample(frame, channel), sample(frame + 1, channel), sample(frame + 2, channel), at: part
                ))
            }
            made += 1
        }
        let unused = min(max(Int(Double(made) * speed) - 1 - dropped, 0), kept.count / channels)
        kept.removeFirst(unused * channels)
        dropped += unused
        return result
    }

    private func sample(_ frame: Int, _ channel: Int) -> Float {
        // The first one also stands in for what came before it.
        let index = (max(frame, 0) - dropped) * channels + channel
        return kept.indices.contains(index) ? kept[index] : 0
    }

    /// Goes through the two in the middle (Catmull-Rom).
    private static func curve(_ before: Float, _ from: Float, _ until: Float, _ after: Float, at part: Float) -> Float {
        let slope = until - before, bend = 2 * before - 5 * from + 4 * until - after, twist = 3 * (from - until) + after - before
        return from + 0.5 * part * (slope + part * (bend + part * twist))
    }
}

/// Makes the sound of slow motion as a file of its own.
///
/// The system can stretch sound while it reads, but when the phone is busy it puts everything after the slow part up to a fifth of a
/// second late, without saying so.
struct SlowSound {
    let track: AVAssetTrack
    let asset: AVAsset

    private let rate = 48_000.0
    private let channels = 2
    /// Two channels of 16 bits.
    static let bytesPerSecond = 48_000.0 * 4

    init(track: AVAssetTrack, asset: AVAsset) {
        self.track = track
        self.asset = asset
    }

    /// Writes a file that lasts exactly as long as asked for.
    func write(_ range: CMTimeRange, speed: Double, lasting duration: CMTime, to destination: URL) throws {
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = range
        // Fills places without sound with silence.
        let output = AVAssetReaderAudioMixOutput(audioTracks: [track], audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVNumberOfChannelsKey: channels, AVSampleRateKey: rate, AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false
        ])
        guard reader.canAdd(output) else { throw CocoaError(.featureUnsupported) }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadUnknown) }
        defer { if reader.status == .reading { reader.cancelReading() } }

        let file = try AVAudioFile(forWriting: destination, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVNumberOfChannelsKey: channels, AVSampleRateKey: rate, AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false
        ], commonFormat: .pcmFormatFloat32, interleaved: true)
        var stretch = SoundStretch(channels: channels, speed: speed, frames: Int((duration.seconds * rate).rounded()))
        while let buffer = output.copyNextSampleBuffer() {
            // Another setting was chosen in the meantime.
            try Task.checkCancellation()
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let sound = try block.dataBytes().withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            try write(stretch.add(sound), to: file)
        }
        // Reading stops in the same way at the end and at an error.
        guard reader.status == .completed else { throw reader.error ?? CocoaError(.fileReadUnknown) }
        try write(stretch.finish(), to: file)
        file.close()
    }

    private func write(_ sound: [Float], to file: AVAudioFile) throws {
        guard !sound.isEmpty else { return }
        let frames = AVAudioFrameCount(sound.count / channels)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames),
              let data = buffer.floatChannelData
        else { throw CocoaError(.fileWriteUnknown) }
        buffer.frameLength = frames
        sound.withUnsafeBufferPointer { data[0].update(from: $0.baseAddress!, count: sound.count) }
        try file.write(from: buffer)
    }
}
