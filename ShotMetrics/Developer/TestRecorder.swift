#if DEBUG
import AVFoundation

/// Records range test clips with the settings planned for the real recorder: H.265 picture, uncompressed sound and
/// a file written in pieces. It exists to find out, on a real iPhone, how shots sound with and without the
/// system's own processing. The real recorder comes in a later phase.
///
/// Every property is used only on `queue`, which is also where the camera delivers its data. That is what makes
/// it safe to mark the class as `@unchecked Sendable`.
final class TestRecorder: NSObject, @unchecked Sendable {
    enum Problem: Error {
        case noPermission, noCamera, cannotRecord, nothingRecorded
    }

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "app.shotmetrics.test-recorder")
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var hasStarted = false
    private var hasReportedFailure = false
    /// Called once per recording if writing fails, for example when the storage is full.
    private var onFailure: (@Sendable (String) -> Void)?

    static let folder = URL.documentsDirectory.appending(path: "TestRecordings")

    /// - Returns: what the system really gave us, to note next to the recording.
    func prepare(usesMeasurementMode: Bool) async throws -> String {
        guard await AVCaptureDevice.requestAccess(for: .video), await AVCaptureDevice.requestAccess(for: .audio) else {
            throw Problem.noPermission
        }
        return try await onQueue { try self.configure(usesMeasurementMode: usesMeasurementMode) }
    }

    func start(named name: String, onFailure: @escaping @Sendable (String) -> Void) async throws {
        try await onQueue {
            try self.startWriting(named: name)
            self.onFailure = onFailure
        }
    }

    func stop() async throws -> URL {
        let finished = try await onQueue { () throws -> FinishedWriter in
            guard let writer = self.writer else { throw Problem.cannotRecord }
            // Cleared whatever happens, so that the next recording can start.
            self.writer = nil
            guard self.hasStarted else {
                writer.cancelWriting()
                throw Problem.nothingRecorded
            }
            guard writer.status == .writing else { throw writer.error ?? Problem.cannotRecord }
            self.videoInput?.markAsFinished()
            self.audioInput?.markAsFinished()
            return FinishedWriter(writer: writer)
        }
        await finished.writer.finishWriting()
        guard finished.writer.status == .completed else { throw finished.writer.error ?? Problem.cannotRecord }
        return finished.writer.outputURL
    }

    func shutDown() {
        queue.async {
            self.session.stopRunning()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    /// Handed over once, after the queue has let go of it.
    private struct FinishedWriter: @unchecked Sendable {
        let writer: AVAssetWriter
    }

    private func onQueue<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result(catching: work)) }
        }
    }

    // MARK: On the queue

    private func configure(usesMeasurementMode: Bool) throws -> String {
        session.stopRunning()
        let audioSession = AVAudioSession.sharedInstance()
        // When this is off, the capture session leaves the audio session exactly as we set it.
        session.automaticallyConfiguresApplicationAudioSession = !usesMeasurementMode
        if usesMeasurementMode {
            try audioSession.setCategory(.playAndRecord, mode: .measurement)
            if let phoneMicrophone = audioSession.availableInputs?.first(where: { $0.portType == .builtInMic }) {
                try audioSession.setPreferredInput(phoneMicrophone)
            }
            try audioSession.setActive(true)
        } else {
            // The capture session sets the category and the microphone, but nothing says that it resets the mode.
            try audioSession.setCategory(.playAndRecord, mode: .default)
            try audioSession.setPreferredInput(nil)
        }

        if session.inputs.isEmpty {
            guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                  let microphone = AVCaptureDevice.default(for: .audio) else { throw Problem.noCamera }
            session.beginConfiguration()
            defer { session.commitConfiguration() }
            session.sessionPreset = .hd1920x1080
            for input in try [AVCaptureDeviceInput(device: camera), AVCaptureDeviceInput(device: microphone)] {
                guard session.canAddInput(input) else { throw Problem.noCamera }
                session.addInput(input)
            }
            for output in [videoOutput, audioOutput] {
                guard session.canAddOutput(output) else { throw Problem.noCamera }
                session.addOutput(output)
            }
            videoOutput.setSampleBufferDelegate(self, queue: queue)
            audioOutput.setSampleBufferDelegate(self, queue: queue)
            if let connection = videoOutput.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }
        }
        session.startRunning()

        let microphone = audioSession.currentRoute.inputs.first?.portName ?? "none"
        return "mode \(audioSession.mode.rawValue), \(Int(audioSession.sampleRate)) Hz, microphone \(microphone), "
            + "gain \(audioSession.inputGain) (\(audioSession.isInputGainSettable ? "settable" : "fixed"))"
    }

    private func startWriting(named name: String) throws {
        guard writer == nil else { throw Problem.cannotRecord }
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let writer = try AVAssetWriter(outputURL: Self.folder.appending(path: "\(name).mov"), fileType: .mov)
        // Must be set before writing starts. A crash then costs at most the last two seconds.
        writer.movieFragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)

        let video = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: videoOutput.recommendedVideoSettings(forVideoCodecType: .hevc, assetWriterOutputFileType: .mov)
        )
        let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 24, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ])
        for input in [video, audio] {
            input.expectsMediaDataInRealTime = true
            guard writer.canAdd(input) else { throw Problem.cannotRecord }
            writer.add(input)
        }
        guard writer.startWriting() else { throw writer.error ?? Problem.cannotRecord }
        self.writer = writer
        videoInput = video
        audioInput = audio
        hasStarted = false
        hasReportedFailure = false
    }
}

extension TestRecorder: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let writer else { return }
        guard writer.status == .writing else {
            if !hasReportedFailure {
                hasReportedFailure = true
                onFailure?(writer.error?.localizedDescription ?? "unknown error")
            }
            return
        }
        let isVideo = output === videoOutput
        if !hasStarted {
            // The first picture sets the start, so that the file doesn't open with a black screen.
            guard isVideo else { return }
            writer.startSession(atSourceTime: buffer.presentationTimeStamp)
            hasStarted = true
        }
        guard let input = isVideo ? videoInput : audioInput else { return }
        // A failed append changes the writer's status, which the next buffer reports.
        if input.isReadyForMoreMediaData {
            input.append(buffer)
        }
    }
}
#endif
