import AVFoundation
import ShotMetricsCore

/// What the recorder needs from a camera. A made-up camera stands in for the real one in tests.
protocol Camera: AnyObject, Sendable {
    /// For the picture on screen. `nil` when there is none to show.
    var previewSession: AVCaptureSession? { get }
    /// Things that end a recording from the outside.
    var problems: AsyncStream<CameraProblem> { get }

    func requestAccess() async -> CameraAccess
    func capabilities() async -> CaptureCapabilities
    /// Turns the camera on, or changes how it films.
    func configure(_ settings: CaptureSettings) async throws
    /// Stays for the recordings that follow.
    /// - Returns: whether the microphone listens that way now.
    func aimMicrophone(_ direction: MicrophoneDirection) async -> Bool
    func setFocusAndExposureLocked(_ isLocked: Bool) async throws
    /// - Parameter withSignals: the app is going to play signals through the loudspeaker.
    /// - Returns: the sound while it is recorded. It ends when the recording does.
    func startRecording(to file: URL, withSignals: Bool) async throws -> AsyncStream<SoundPiece>
    /// Returns when the file is complete.
    func stopRecording() async throws
    func turnOff() async
}

struct SoundPiece: Sendable {
    let samples: [Float]
    let sampleRate: Int
}

enum CameraAccess: Sendable {
    case granted, cameraDenied, microphoneDenied
}

enum CameraProblem: Sendable {
    /// A phone call, or another app that needs the camera or the microphone.
    case interrupted
    /// The system turned the camera off because the phone is too hot.
    case overheated
    case writingFailed
}

enum CameraError: Error {
    case notAvailable, cannotRecord, nothingRecorded
}
