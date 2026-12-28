import AVFoundation
import ShotMetricsCore
import os

/// The rear camera and the microphone.
///
/// It writes H.265 video and uncompressed sound, because compression and automatic volume blur the sharp start of a
/// shot. The file is written in pieces, so a crash costs at most the last seconds.
///
/// Every property is used only on `queue`, which is also where the camera delivers its data. That is what makes it
/// safe to mark the class as `@unchecked Sendable`.
final class PhoneCamera: NSObject, Camera, @unchecked Sendable {
    let previewSession: AVCaptureSession?
    let problems: AsyncStream<CameraProblem>

    private let session = AVCaptureSession()
    private let reportProblem: AsyncStream<CameraProblem>.Continuation
    private let queue = DispatchQueue(label: "app.shotmetrics.camera", qos: .userInitiated)
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()
    private let log = Logger(subsystem: "app.shotmetrics", category: "camera")
    private var cameraInput: AVCaptureDeviceInput?
    /// Knows how the phone is held, also when the screen's rotation is locked.
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var recording: Recording?
    private var microphone = MicrophoneDirection.allAround

    /// One file being written.
    private struct Recording {
        let writer: AVAssetWriter
        let video: AVAssetWriterInput
        let audio: AVAssetWriterInput
        let sound: AsyncStream<SoundPiece>.Continuation
        var hasStarted = false
        var hasFailed = false
        /// Sound that the file isn't ready for yet. It must not be lost, because the shots are in it.
        var waitingSound: [CMSampleBuffer] = []
        var lostPictures = 0

        mutating func writeWaitingSound() {
            while audio.isReadyForMoreMediaData, writer.status == .writing, !waitingSound.isEmpty {
                audio.append(waitingSound.removeFirst())
            }
        }
    }

    override init() {
        previewSession = session
        (problems, reportProblem) = AsyncStream.makeStream()
        super.init()
        observeSession()
    }

    func requestAccess() async -> CameraAccess {
        guard await AVCaptureDevice.requestAccess(for: .video) else { return .cameraDenied }
        guard await AVCaptureDevice.requestAccess(for: .audio) else { return .microphoneDenied }
        return .granted
    }

    func capabilities() async -> CaptureCapabilities { await Self.capabilities() }

    func configure(_ settings: CaptureSettings) async throws {
        try await onQueue { try self.applyConfiguration(settings) }
    }

    func setFocusAndExposureLocked(_ isLocked: Bool) async throws {
        try await onQueue {
            guard let device = self.cameraInput?.device else { throw CameraError.notAvailable }
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            let focus: AVCaptureDevice.FocusMode = isLocked ? .locked : .continuousAutoFocus
            let exposure: AVCaptureDevice.ExposureMode = isLocked ? .locked : .continuousAutoExposure
            if device.isFocusModeSupported(focus) { device.focusMode = focus }
            if device.isExposureModeSupported(exposure) { device.exposureMode = exposure }
        }
    }

    func startRecording(to file: URL, withSignals: Bool) async throws -> AsyncStream<SoundPiece> {
        try await onQueue { try self.startWriting(to: file, withSignals: withSignals) }
    }

    func stopRecording() async throws {
        let finished = try await onQueue { () throws -> FinishedWriter in
            guard var recording = self.recording else { throw CameraError.cannotRecord }
            // Cleared whatever happens, so that the next recording can start.
            self.recording = nil
            recording.sound.finish()
            guard recording.hasStarted else {
                recording.writer.cancelWriting()
                throw CameraError.nothingRecorded
            }
            guard recording.writer.status == .writing else {
                throw recording.writer.error ?? CameraError.cannotRecord
            }
            recording.video.markAsFinished()
            // Gives a slow phone a moment to take the last sound.
            let deadline = Date.now.addingTimeInterval(2)
            recording.writeWaitingSound()
            while !recording.waitingSound.isEmpty, recording.writer.status == .writing, Date.now < deadline {
                Thread.sleep(forTimeInterval: 0.01)
                recording.writeWaitingSound()
            }
            if recording.lostPictures > 0 { self.log.error("Pictures lost: \(recording.lostPictures)") }
            guard recording.waitingSound.isEmpty else {
                self.log.error("Sound lost at the end: \(recording.waitingSound.count) pieces")
                recording.audio.markAsFinished()
                return FinishedWriter(writer: recording.writer, lostSound: true)
            }
            recording.audio.markAsFinished()
            return FinishedWriter(writer: recording.writer, lostSound: false)
        }
        await finished.writer.finishWriting()
        guard finished.writer.status == .completed else { throw finished.writer.error ?? CameraError.cannotRecord }
        // The recorder tells the user that the end is missing.
        if finished.lostSound { throw CameraError.cannotRecord }
    }

    func turnOff() async {
        try? await onQueue {
            self.session.stopRunning()
            // Lets music that was playing go on.
            let audio = AVAudioSession.sharedInstance()
            try? audio.setActive(false, options: .notifyOthersOnDeactivation)
            // The setup for filming would play the video through the earpiece.
            do {
                try audio.setCategory(.playback, mode: .default)
            } catch {
                self.log.error("The sound could not be set up for playback: \(error.localizedDescription)")
            }
        }
    }

    /// Handed over once, after the queue has let go of it.
    private struct FinishedWriter: @unchecked Sendable {
        let writer: AVAssetWriter
        let lostSound: Bool
    }

    private func onQueue<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result(catching: work)) }
        }
    }

    // MARK: Choosing how to film

    private static func device(for lens: CaptureSettings.Lens) -> AVCaptureDevice? {
        let type: AVCaptureDevice.DeviceType = switch lens {
        case .ultraWide: .builtInUltraWideCamera
        case .wide: .builtInWideAngleCamera
        case .telephoto: .builtInTelephotoCamera
        }
        return AVCaptureDevice.default(type, for: .video, position: .back)
    }

    private static func format(for settings: CaptureSettings, on device: AVCaptureDevice) -> AVCaptureDevice.Format? {
        let rate = Double(settings.framesPerSecond)
        func highestRate(_ format: AVCaptureDevice.Format) -> Double {
            format.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0
        }
        return device.formats.filter { format in
            let size = format.formatDescription.dimensions
            return size.width == settings.resolution.width && size.height == settings.resolution.height
                // Ordinary 8-bit colour. The others are for HDR.
                && format.formatDescription.mediaSubType.rawValue == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
                && format.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= rate && rate <= $0.maxFrameRate }
        }
        // Formats made for higher speeds have a poorer picture.
        .min { highestRate($0) < highestRate($1) }
    }

    // MARK: On the queue

    private func applyConfiguration(_ settings: CaptureSettings) throws {
        guard recording == nil else { throw CameraError.cannotRecord }
        guard let device = Self.device(for: settings.lens), let format = Self.format(for: settings, on: device) else {
            throw CameraError.notAvailable
        }
        configureAudioSession()

        session.beginConfiguration()
        do {
            defer { session.commitConfiguration() }
            // The format is chosen below, not by the session.
            session.sessionPreset = .inputPriority
            session.automaticallyConfiguresCaptureDeviceForWideColor = false
            try connect(device)
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            device.activeFormat = format
            if format.supportedColorSpaces.contains(.sRGB) { device.activeColorSpace = .sRGB }
            let frame = CMTime(value: 1, timescale: CMTimeScale(settings.framesPerSecond))
            device.activeVideoMinFrameDuration = frame
            device.activeVideoMaxFrameDuration = frame
            // A lock stays on the camera itself, also after the screen has closed.
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
        }
        if !session.isRunning { session.startRunning() }
        guard session.isRunning else { throw CameraError.notAvailable }
    }

    private func connect(_ device: AVCaptureDevice) throws {
        if cameraInput?.device != device {
            let input = try AVCaptureDeviceInput(device: device)
            let previous = cameraInput
            if let previous { session.removeInput(previous) }
            guard session.canAddInput(input) else {
                if let previous { session.addInput(previous) }
                throw CameraError.notAvailable
            }
            session.addInput(input)
            cameraInput = input
            rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
        }
        guard session.outputs.isEmpty else { return }
        guard let microphone = AVCaptureDevice.default(for: .audio) else { throw CameraError.notAvailable }
        let audioInput = try AVCaptureDeviceInput(device: microphone)
        guard session.canAddInput(audioInput), session.canAddOutput(videoOutput), session.canAddOutput(audioOutput) else {
            throw CameraError.notAvailable
        }
        session.addInput(audioInput)
        session.addOutput(videoOutput)
        session.addOutput(audioOutput)
        // Every picture matters in a recording, so a late one waits instead of being thrown away.
        videoOutput.alwaysDiscardsLateVideoFrames = false
        videoOutput.setSampleBufferDelegate(self, queue: queue)
        audioOutput.setSampleBufferDelegate(self, queue: queue)
    }

    /// Asks for sound with as little processing as possible. If that fails, the capture session sets up the sound the
    /// usual way: a recording with processed sound is better than none.
    private func configureAudioSession(withSignals: Bool = false) {
        let audio = AVAudioSession.sharedInstance()
        do {
            session.automaticallyConfiguresApplicationAudioSession = false
            // Without this, anything the app plays while filming comes from the earpiece.
            try audio.setCategory(.playAndRecord, mode: .measurement, options: withSignals ? [.defaultToSpeaker] : [])
            // The capture session doesn't choose a microphone when we set up the sound ourselves. Headphones would be
            // close to the wrong person.
            if let phoneMicrophone = audio.availableInputs?.first(where: { $0.portType == .builtInMic }) {
                microphone.aim(phoneMicrophone)
                try audio.setPreferredInput(phoneMicrophone)
            }
            try audio.setActive(true)
        } catch {
            log.error("Measurement mode is not available: \(error.localizedDescription)")
            session.automaticallyConfiguresApplicationAudioSession = true
        }
        log.info("Sound: mode \(audio.mode.rawValue, privacy: .public), \(audio.sampleRate) Hz")
    }

    private func startWriting(to file: URL, withSignals: Bool) throws -> AsyncStream<SoundPiece> {
        // A phone call turns our sound off, and it doesn't come back by itself.
        configureAudioSession(withSignals: withSignals)
        // The system may have stopped the camera since the screen opened.
        if !session.isRunning { session.startRunning() }
        guard recording == nil, session.isRunning else { throw CameraError.cannotRecord }
        let writer = try AVAssetWriter(outputURL: file, fileType: .mov)
        // Must be set before writing starts.
        writer.movieFragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)

        let video = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: videoOutput.recommendedVideoSettings(forVideoCodecType: .hevc, assetWriterOutputFileType: .mov)
        )
        // Tells players how to turn the picture, which is cheaper than turning every frame.
        let angle = rotation?.videoRotationAngleForHorizonLevelCapture ?? 90
        video.transform = CGAffineTransform(rotationAngle: angle * .pi / 180)
        let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 24, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ])
        for input in [video, audio] {
            input.expectsMediaDataInRealTime = true
            guard writer.canAdd(input) else { throw CameraError.cannotRecord }
            writer.add(input)
        }
        guard writer.startWriting() else { throw writer.error ?? CameraError.cannotRecord }
        let (sound, continuation) = AsyncStream.makeStream(of: SoundPiece.self)
        recording = Recording(writer: writer, video: video, audio: audio, sound: continuation)
        return sound
    }

    // MARK: Interruptions

    private func observeSession() {
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(wasInterrupted), name: AVCaptureSession.wasInterruptedNotification, object: session)
        center.addObserver(self, selector: #selector(hadError), name: AVCaptureSession.runtimeErrorNotification, object: session)
    }

    @objc private func wasInterrupted(_ notification: Notification) {
        let reason = (notification.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int)
            .flatMap(AVCaptureSession.InterruptionReason.init(rawValue:))
        log.info("The camera was interrupted, reason \(reason?.rawValue ?? 0)")
        reportProblem.yield(reason == .videoDeviceNotAvailableDueToSystemPressure ? .overheated : .interrupted)
    }

    @objc private func hadError(_ notification: Notification) {
        let error = notification.userInfo?[AVCaptureSessionErrorKey] as? NSError
        log.error("The camera failed: \(error?.localizedDescription ?? "unknown")")
        reportProblem.yield(.interrupted)
    }
}

extension PhoneCamera {
    func aimMicrophone(_ direction: MicrophoneDirection) async -> Bool {
        let works = try? await onQueue {
            self.microphone = direction
            self.configureAudioSession()
            if direction.isUsed(by: .sharedInstance()) { return true }
            self.microphone = .allAround
            self.configureAudioSession()
            return false
        }
        return works ?? false
    }

    /// Can be asked without turning the camera on.
    static func capabilities() async -> CaptureCapabilities {
        var modes: Set<CaptureSettings> = []
        for lens in CaptureSettings.Lens.allCases {
            guard let device = Self.device(for: lens) else { continue }
            for resolution in CaptureSettings.Resolution.allCases {
                for rate in CaptureSettings.frameRates {
                    let settings = CaptureSettings(lens: lens, resolution: resolution, framesPerSecond: rate)
                    if Self.format(for: settings, on: device) != nil { modes.insert(settings) }
                }
            }
        }
        return CaptureCapabilities(modes: modes)
    }
}

extension PhoneCamera: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let current = recording, !current.hasFailed else { return }
        guard current.writer.status == .writing else {
            recording?.hasFailed = true
            reportProblem.yield(.writingFailed)
            return
        }
        let isVideo = output === videoOutput
        if !current.hasStarted {
            // The first picture sets the start, so that the file doesn't open with a black screen.
            guard isVideo else { return }
            current.writer.startSession(atSourceTime: buffer.presentationTimeStamp)
            recording?.hasStarted = true
        }
        // A failed append changes the writer's status, which the next buffer reports.
        if !isVideo {
            recording?.waitingSound.append(buffer)
            recording?.writeWaitingSound()
        } else if current.video.isReadyForMoreMediaData {
            current.video.append(buffer)
        } else {
            recording?.lostPictures += 1
        }
        if !isVideo, let piece = Self.soundPiece(from: buffer) {
            current.sound.yield(piece)
        }
    }

    /// The first channel, as numbers between -1 and 1. `nil` for a format the microphone isn't expected to use.
    private static func soundPiece(from buffer: CMSampleBuffer) -> SoundPiece? {
        guard let format = buffer.formatDescription, let description = format.audioStreamBasicDescription,
              description.mFormatID == kAudioFormatLinearPCM,
              let pcmFormat = AVAudioFormat(cmAudioFormatDescription: format) as AVAudioFormat?,
              let pcm = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: AVAudioFrameCount(buffer.numSamples))
        else { return nil }
        pcm.frameLength = pcm.frameCapacity
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
            buffer, at: 0, frameCount: Int32(buffer.numSamples), into: pcm.mutableAudioBufferList
        )
        guard status == noErr else { return nil }
        let frames = Int(pcm.frameLength), stride = pcm.stride
        let samples: [Float]
        if let channel = pcm.floatChannelData?[0] {
            samples = (0..<frames).map { channel[$0 * stride] }
        } else if let channel = pcm.int16ChannelData?[0] {
            samples = (0..<frames).map { Float(channel[$0 * stride]) / 32_768 }
        } else {
            return nil
        }
        return SoundPiece(samples: samples, sampleRate: Int(description.mSampleRate))
    }
}
