import AVFoundation
import Observation
import os
import ShotMetricsCore
import ShotMetricsMedia
import UIKit

/// What can force a recording to end. Replaced in tests.
struct PhoneConditions: Sendable {
    /// `nil` when the system doesn't say.
    var freeBytes: @MainActor () -> Int64?
    var isTooHot: @MainActor () -> Bool
    /// Asks the system for time to finish if the user leaves the app. Returns what ends that request.
    var beginWork: @MainActor () -> @MainActor () -> Void = { {} }

    static let current = PhoneConditions(
        freeBytes: {
            // Includes what the system would clear away for something the user asked for.
            try? URL.applicationSupportDirectory
                .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                .volumeAvailableCapacityForImportantUsage
        },
        isTooHot: { ProcessInfo.processInfo.thermalState == .critical },
        beginWork: {
            var task = UIBackgroundTaskIdentifier.invalid
            @MainActor func end() {
                guard task != .invalid else { return }
                UIApplication.shared.endBackgroundTask(task)
                task = .invalid
            }
            // The system ends an app that doesn't give the time back.
            task = UIApplication.shared.beginBackgroundTask { end() }
            return { end() }
        }
    )
}

/// Films a run and saves it as a session. Whatever ends the recording, what was filmed is kept.
@MainActor
@Observable
final class RecorderModel {
    enum State: Equatable {
        case preparing
        case noAccess(CameraAccess)
        case notAvailable
        case ready
        case recording
        case saving
    }

    private(set) var state = State.preparing
    private(set) var settings: CaptureSettings
    private(set) var capabilities = CaptureCapabilities(modes: [])
    private(set) var isFocusLocked = false
    /// What the microphone has heard so far. The full analysis afterwards replaces it.
    private(set) var run: LiveRun?
    /// When the beep sounded, for the clock on screen.
    private(set) var beepTime: Date?
    /// Nothing comes from the microphone, so no shots can be found.
    private(set) var isSilent = false
    /// Why a recording ended, or didn't start, unless the user ended it.
    var notice: LocalizedStringResource?
    private(set) var finishedSession: Session?

    /// The app's own start signal, for training without a shot timer.
    let signal: SignalModel

    private let camera: any Camera
    private let store: SessionStore
    private let phone: PhoneConditions
    private let defaults: UserDefaults
    /// Longer recordings can't be analysed.
    private let maximumSeconds: Double
    private let log = Logger(subsystem: "app.shotmetrics", category: "recording")
    private var recordingID: UUID?
    private var isPreparing = false
    private var endWork: (@MainActor () -> Void)?
    private var started = Date.distantPast
    private var lastSound = Date.distantPast
    private var lastShot: Date?
    /// Something ended the recording before the camera had started it.
    private var endedWhileStarting = false
    private var reasonWhileStarting: LocalizedStringResource?
    private var watchers: [Task<Void, Never>] = []
    private var problemWatcher: Task<Void, Never>?

    init(
        camera: any Camera, store: SessionStore, phone: PhoneConditions = .current, defaults: UserDefaults = .standard,
        maximumSeconds: Double = AudioFileReader.defaultMaximumSeconds - 30, signal: SignalModel? = nil
    ) {
        self.camera = camera
        self.store = store
        self.phone = phone
        self.defaults = defaults
        self.maximumSeconds = maximumSeconds
        self.signal = signal ?? SignalModel(player: SignalPlayer(), defaults: defaults)
        settings = .chosen(in: defaults)
    }

    var previewSession: AVCaptureSession? { camera.previewSession }

    /// How much can be filmed, or `nil` when the system doesn't say. Stored, because asking the system is slow.
    private(set) var secondsLeft: Double?

    private func updateSecondsLeft() {
        secondsLeft = phone.freeBytes().map { StorageLimit(settings: settings).secondsLeft(freeBytes: $0) }
    }

    // MARK: Getting ready

    func prepare() async {
        // The screen asks again when the app becomes active, for example after a permission question.
        guard !isPreparing, state != .recording, state != .saving else { return }
        isPreparing = true
        defer { isPreparing = false }
        state = .preparing
        let access = await camera.requestAccess()
        guard access == .granted else {
            state = .noAccess(access)
            return
        }
        capabilities = await camera.capabilities()
        guard let possible = capabilities.closest(to: settings) else {
            state = .notAvailable
            return
        }
        do {
            try await camera.configure(possible)
            settings = possible
            // Setting up the camera also unlocks it.
            isFocusLocked = false
            updateSecondsLeft()
            await aimMicrophone()
            state = .ready
        } catch {
            log.error("The camera could not be started: \(error.localizedDescription)")
            state = .notAvailable
        }
        watchForProblems()
    }

    private func aimMicrophone() async {
        let direction = MicrophoneDirection.chosen(in: defaults)
        guard await !camera.aimMicrophone(direction), direction != .allAround else { return }
        // Told once. After that the setting says what is true.
        defaults.set(MicrophoneDirection.allAround.rawValue, forKey: MicrophoneDirection.key)
        notice = "This iPhone can't aim its microphone toward the shooter, so it listens all around. The setting has been changed back."
    }

    func change(to wanted: CaptureSettings) async {
        guard state == .ready, let possible = capabilities.closest(to: wanted) else { return }
        do {
            try await camera.configure(possible)
            settings = possible
            isFocusLocked = false
            updateSecondsLeft()
            CaptureSettings.choose(possible, in: defaults)
        } catch {
            log.error("The camera settings could not be changed: \(error.localizedDescription)")
            notice = "The camera couldn't change its settings. Try again."
        }
    }

    func toggleFocusLock() async {
        do {
            try await camera.setFocusAndExposureLocked(!isFocusLocked)
            isFocusLocked.toggle()
        } catch {
            notice = "The camera couldn't lock focus and exposure."
        }
    }

    // MARK: Recording

    func start() async {
        guard state == .ready else { return }
        if let free = phone.freeBytes(), !StorageLimit(settings: settings).canStart(freeBytes: free) {
            notice = "There isn't enough free storage to film a run. Free up some space and try again."
            return
        }
        if phone.isTooHot() {
            notice = "The phone is too hot to film. Let it cool down in the shade and try again."
            return
        }
        // Set before the first pause, so that a second tap does nothing.
        state = .recording
        finishedSession = nil
        run = nil
        beepTime = nil
        lastShot = nil
        endedWhileStarting = false
        reasonWhileStarting = nil
        // Held all the way until the recording is saved, because leaving the app also stops the camera, and either can
        // be noticed first.
        endWork = phone.beginWork()
        let id = UUID()
        do {
            // Filmed straight into its final place. After a crash, the next launch finds it there.
            let file = try store.newRecording(id: id)
            let sound = try await camera.startRecording(to: file, withSignals: signal.settings.isOn)
            recordingID = id
            started = .now
            lastSound = .now
            watchers = [listen(to: sound), watchPhone()]
        } catch {
            log.error("The recording could not start: \(error.localizedDescription)")
            store.discardEmptyRecording(id: id)
            finishWork()
            state = .ready
            notice = "The recording couldn't start. Try again."
        }
        if endedWhileStarting { await stop(because: reasonWhileStarting) } else if state == .recording { signal.start() }
    }

    private func finishWork() {
        endWork?()
        endWork = nil
    }

    func stop() async {
        await stop(because: nil)
    }

    /// Filming isn't allowed in the background.
    func stopForBackground() async {
        await stop(because: "The recording ended when you left the app. What was filmed is saved.")
    }

    func turnOff() async {
        problemWatcher?.cancel()
        problemWatcher = nil
        // Before the camera, which turns off the sound that the player uses.
        signal.cancel()
        await camera.turnOff()
    }

    private func stop(because reason: LocalizedStringResource?) async {
        guard state == .recording else { return }
        guard let id = recordingID else {
            // The camera hasn't answered yet. `start` ends the recording as soon as it has.
            endedWhileStarting = true
            reasonWhileStarting = reasonWhileStarting ?? reason
            return
        }
        state = .saving
        recordingID = nil
        signal.cancel()
        watchers.forEach { $0.cancel() }
        watchers = []
        isSilent = false
        notice = reason

        do {
            try await camera.stopRecording()
        } catch {
            // The file is written in pieces, so what came before the problem can still be used.
            log.error("The recording could not be finished: \(error.localizedDescription)")
            notice = reason ?? "The recording ended early. What was filmed is saved."
            await checkForDamage(id)
        }
        save(id)
    }

    private func checkForDamage(_ id: UUID) async {
        guard let file = store.recordedFile(id: id) else { return }
        do {
            _ = try await VideoInspector().inspect(file)
        } catch {
            log.error("The recording is damaged: \(error.localizedDescription)")
            notice = "The recording was damaged and may not be playable. The file is kept in the library."
        }
    }

    private func save(_ id: UUID) {
        do {
            finishedSession = try store.addRecording(id: id)
        } catch CocoaError.fileNoSuchFile {
            store.discardEmptyRecording(id: id)
            notice = "Nothing was recorded. Try again."
        } catch {
            log.error("The recording could not be added to the library: \(error.localizedDescription)")
            notice = "The recording is on your phone, but couldn't be added to the library. The app tries again the next time it starts."
        }
        updateSecondsLeft()
        finishWork()
        state = .ready
    }

}

// MARK: - While recording

extension RecorderModel {
    private func listen(to sound: AsyncStream<SoundPiece>) -> Task<Void, Never> {
        // Away from the main actor, so that the picture and the buttons stay smooth.
        let settings = DetectionSettings.chosen(in: defaults)
        return Task.detached(priority: .userInitiated) { [weak self] in
            var detector: LiveDetector?
            var heard: Int64 = 0
            for await piece in sound {
                guard !Task.isCancelled else { return }
                var current = detector ?? LiveDetector(sampleRate: piece.sampleRate, settings: settings)
                let update = current.append(piece.samples)
                detector = current
                heard += Int64(piece.samples.count)
                // A working microphone always has some noise.
                if piece.samples.contains(where: { $0 != 0 }) { await self?.heardSomething() }
                if let update {
                    let end = heard
                    func secondsSince(_ position: AudioPosition) -> Double { Double(end - position.sampleIndex) / Double(piece.sampleRate) }
                    await self?.show(
                        update, secondsSinceBeep: update.beep.map(secondsSince), secondsSinceShot: update.lastSign.map(secondsSince)
                    )
                }
            }
        }
    }

    private func heardSomething() {
        lastSound = .now
        if isSilent { isSilent = false }
    }

    private func show(_ update: LiveRun, secondsSinceBeep: Double?, secondsSinceShot: Double?) {
        guard state == .recording else { return }
        if update.beep != run?.beep {
            beepTime = secondsSinceBeep.map { Date.now.addingTimeInterval(-$0) }
        }
        if update.hasNewShot(since: run) { lastShot = secondsSinceShot.map { Date.now.addingTimeInterval(-$0) } }
        run = update
    }

    private func watchPhone() -> Task<Void, Never> {
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                self.checkPhone()
            }
        }
    }

    private func checkPhone() {
        if let free = phone.freeBytes(), StorageLimit(settings: settings).mustStop(freeBytes: free) {
            endEarly("The recording ended because the phone is almost full. What was filmed is saved.")
        } else if phone.isTooHot() {
            endEarly(Self.tooHot)
        } else if -started.timeIntervalSinceNow >= maximumSeconds {
            endEarly("The recording ended because longer videos can't be analysed. What was filmed is saved.")
        }
        if isRunOver { Task { await stop() } }
        isSilent = -lastSound.timeIntervalSinceNow > 2
    }

    /// The user has asked the app to end the filming when nobody has fired for a while.
    private var isRunOver: Bool {
        guard signal.settings.isOn, let limit = signal.settings.stopSeconds, let lastShot, !signal.isParComing else { return false }
        // Others on the range fire too. Their shots say nothing about a run that hasn't started.
        if case .waiting = signal.state { return false }
        if let start = signal.soundedAt, lastShot < start { return false }
        return -lastShot.timeIntervalSinceNow >= Double(limit)
    }

    private static let tooHot: LocalizedStringResource =
        "The recording ended because the phone is too hot. What was filmed is saved."

    /// In a task of its own, because stopping cancels the one that noticed the problem.
    private func endEarly(_ reason: LocalizedStringResource) {
        Task { await stop(because: reason) }
    }

    private func watchForProblems() {
        guard problemWatcher == nil else { return }
        problemWatcher = Task { [weak self, camera] in
            for await problem in camera.problems {
                switch problem {
                case .interrupted:
                    self?.endEarly("The recording was interrupted. What was filmed is saved.")
                case .overheated:
                    self?.endEarly(Self.tooHot)
                case .writingFailed:
                    self?.endEarly("The recording ended early. What was filmed is saved.")
                }
            }
        }
    }
}
