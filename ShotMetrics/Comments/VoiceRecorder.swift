import AVFoundation

/// Records what the user says about a video.
@MainActor
protocol VoiceRecorder: AnyObject {
    func start(to file: URL) async throws
    /// Finishes the file. The system can have stopped the recording before, for example for a phone call.
    func stop()
}

enum VoiceFile {
    /// How long the sound in a file is. Throws when there is none that can be read.
    static func seconds(of file: URL) throws -> Double {
        let audio = try AVAudioFile(forReading: file)
        return Double(audio.length) / audio.fileFormat.sampleRate
    }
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

    func stop() {
        recorder?.stop()
        recorder = nil
    }
}

#if DEBUG
/// For tests, which can't speak: a tone as long as the time between start and stop, or as it is told.
final class FakeVoiceRecorder: VoiceRecorder {
    var seconds: Double?
    var error: (any Error)?
    var delay = Duration.zero
    private var file: URL?
    private var started = Date.now
    var isRecording: Bool { file != nil }

    func start(to file: URL) async throws {
        try await Task.sleep(for: delay)
        if let error { throw error }
        (self.file, started) = (file, .now)
    }

    func stop() {
        guard let file else { return }
        try? Self.write(seconds ?? -started.timeIntervalSinceNow, to: file)
        self.file = nil
    }

    /// As the system does for a phone call.
    func interrupt() { stop() }

    /// As when the phone is full.
    func damage() {
        if let file { try? Data("nonsense".utf8).write(to: file) }
        file = nil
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
