#if DEBUG
import AVFoundation
import ShotMetricsCore
import ShotMetricsMedia

/// "Films" by copying a video that already exists, for tests and for the simulator, which has no camera.
final class FakeCamera: Camera, @unchecked Sendable {
    let previewSession: AVCaptureSession? = nil
    let problems: AsyncStream<CameraProblem>
    let causeProblem: AsyncStream<CameraProblem>.Continuation

    var access = CameraAccess.granted
    var startError: (any Error)?
    var stopError: (any Error)?
    /// How long the camera takes to answer.
    var delay = Duration.zero
    /// Delivers the sound as slowly as it would be heard, instead of all at once.
    var isLive = false
    /// What ends up in the file. `nil` leaves no file at all.
    var video: URL?
    private(set) var configured: [CaptureSettings] = []
    private(set) var isOn = false
    var canAim = true
    private(set) var microphone = MicrophoneDirection.allAround
    private(set) var isForSignals = false
    private var file: URL?
    private var sound: Task<Void, Never>?

    init(video: URL?) {
        self.video = video
        (problems, causeProblem) = AsyncStream.makeStream()
    }

    func requestAccess() async -> CameraAccess {
        try? await Task.sleep(for: delay)
        return access
    }

    func capabilities() async -> CaptureCapabilities {
        CaptureCapabilities(modes: [
            .standard, CaptureSettings(lens: .wide, resolution: .fullHD, framesPerSecond: 30),
            CaptureSettings(lens: .wide, resolution: .ultraHD, framesPerSecond: 30),
            CaptureSettings(lens: .ultraWide, resolution: .fullHD, framesPerSecond: 30)
        ])
    }

    func configure(_ settings: CaptureSettings) async throws {
        configured.append(settings)
        isOn = true
    }

    func aimMicrophone(_ direction: MicrophoneDirection) async -> Bool {
        guard canAim else { return direction == .allAround }
        microphone = direction
        return true
    }

    func setFocusAndExposureLocked(_ isLocked: Bool) async throws {}

    func startRecording(to file: URL, withSignals: Bool) async throws -> AsyncStream<SoundPiece> {
        isForSignals = withSignals
        try await Task.sleep(for: delay)
        if let startError { throw startError }
        self.file = file
        let (stream, continuation) = AsyncStream.makeStream(of: SoundPiece.self)
        let video = video, isLive = isLive
        sound = Task {
            defer { continuation.finish() }
            guard let video, let audio = try? await AudioFileReader().readAudio(from: video) else { return }
            let clock = ContinuousClock(), beginning = clock.now
            for start in stride(from: 0, to: audio.samples.count, by: 1_024) where !Task.isCancelled {
                let piece = Array(audio.samples[start..<min(start + 1_024, audio.samples.count)])
                if isLive { try? await clock.sleep(until: beginning + .seconds(Double(start + 1_024) / Double(audio.timeline.sampleRate))) }
                continuation.yield(SoundPiece(samples: piece, sampleRate: audio.timeline.sampleRate))
            }
        }
        return stream
    }

    func stopRecording() async throws {
        sound?.cancel()
        if let video, let file {
            try FileManager.default.copyItem(at: video, to: file)
        }
        if let stopError { throw stopError }
    }

    func turnOff() async { isOn = false }
}
#endif
