import AVFoundation

/// Records what the user says about a video.
@MainActor
protocol VoiceRecorder: AnyObject {
    func start(to file: URL) async throws
    /// - Returns: how many seconds there are.
    func stop() -> Double
}

struct NoMicrophone: LocalizedError {
    var errorDescription: String? {
        String(localized: "ShotMetrics isn't allowed to use the microphone. You can change that in the Settings app.")
    }
}

final class PhoneVoiceRecorder: VoiceRecorder {
    private var recorder: AVAudioRecorder?

    func start(to file: URL) async throws {
        guard await AVAudioApplication.requestRecordPermission() else { throw NoMicrophone() }
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playAndRecord, mode: .default, options: .defaultToSpeaker)
        try audio.setActive(true)
        let recorder = try AVAudioRecorder(url: file, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96_000
        ])
        guard recorder.record() else { throw CocoaError(.fileWriteUnknown) }
        self.recorder = recorder
    }

    func stop() -> Double {
        guard let recorder else { return 0 }
        let seconds = recorder.currentTime
        recorder.stop()
        self.recorder = nil
        return seconds
    }
}

#if DEBUG
/// For tests, which can't speak: a tone as long as the time between start and stop, or as it is told.
final class FakeVoiceRecorder: VoiceRecorder {
    var seconds: Double?
    var error: (any Error)?
    private var file: URL?
    private var started = Date.now

    func start(to file: URL) async throws {
        if let error { throw error }
        (self.file, started) = (file, .now)
    }

    func stop() -> Double {
        guard let file else { return 0 }
        let seconds = seconds ?? -started.timeIntervalSinceNow
        try? Self.write(seconds, to: file)
        self.file = nil
        return seconds
    }

    static func write(_ seconds: Double, to file: URL, loudness: Float = 0.5) throws {
        let audio = try AVAudioFile(forWriting: file, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1
        ])
        let frames = AVAudioFrameCount(seconds * 48_000)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: frames),
              let samples = buffer.floatChannelData?[0] else { throw CocoaError(.fileWriteUnknown) }
        buffer.frameLength = frames
        for index in 0..<Int(frames) { samples[index] = loudness * sin(Float(index) * 2 * .pi * 500 / 48_000) }
        try audio.write(from: buffer)
        audio.close()
    }
}
#endif
