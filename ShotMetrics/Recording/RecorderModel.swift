import AVFoundation
import Observation
import os
import ShotMetricsCore
import ShotMetricsMedia

/// What can force a recording to end. Replaced in tests.
struct PhoneConditions: Sendable {
    /// `nil` when the system doesn't say.
    var freeBytes: @MainActor () -> Int64?
    var isTooHot: @MainActor () -> Bool

    static let current = PhoneConditions(
        freeBytes: {
            // Includes what the system would clear away for something the user asked for.
            try? URL.applicationSupportDirectory
                .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                .volumeAvailableCapacityForImportantUsage
        },
        isTooHot: { ProcessInfo.processInfo.thermalState == .critical }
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
    /// Why a recording ended, or didn't start, unless the user ended it.
    var notice: LocalizedStringResource?
    private(set) var finishedSession: Session?

    private let camera: any Camera
    private let store: SessionStore
    private let phone: PhoneConditions
    private let defaults: UserDefaults
    private let log = Logger(subsystem: "app.shotmetrics", category: "recording")
    private var recordingID: UUID?
    private var isPreparing = false
    /// Something ended the recording before the camera had started it.
    private var endedWhileStarting = false
    private var reasonWhileStarting: LocalizedStringResource?
    private var watchers: [Task<Void, Never>] = []
    private var problemWatcher: Task<Void, Never>?

    private static let settingsKey = "captureSettings"

    init(
        camera: any Camera, store: SessionStore, phone: PhoneConditions = .current, defaults: UserDefaults = .standard
    ) {
        self.camera = camera
        self.store = store
        self.phone = phone
        self.defaults = defaults
        let saved = defaults.data(forKey: Self.settingsKey)
        settings = saved.flatMap { try? JSONDecoder().decode(CaptureSettings.self, from: $0) } ?? .standard
    }

    var previewSession: AVCaptureSession? { camera.previewSession }

    /// Minutes and seconds that fit on the phone, or `nil` when the system doesn't say.
    var secondsLeft: Double? {
        phone.freeBytes().map { StorageLimit(settings: settings).secondsLeft(freeBytes: $0) }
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
            state = .ready
        } catch {
            log.error("The camera could not be started: \(error.localizedDescription)")
            state = .notAvailable
        }
        watchForProblems()
    }

    func change(to wanted: CaptureSettings) async {
        guard state == .ready, let possible = capabilities.closest(to: wanted) else { return }
        do {
            try await camera.configure(possible)
            settings = possible
            isFocusLocked = false
            defaults.set(try JSONEncoder().encode(possible), forKey: Self.settingsKey)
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
        // Set before the first pause, so that a second tap does nothing.
        state = .recording
        run = nil
        beepTime = nil
        endedWhileStarting = false
        reasonWhileStarting = nil
        let id = UUID()
        do {
            // Filmed straight into its final place. After a crash, the next launch finds it there.
            let file = try store.newRecording(id: id)
            let sound = try await camera.startRecording(to: file)
            recordingID = id
            watchers = [listen(to: sound), watchPhone()]
        } catch {
            log.error("The recording could not start: \(error.localizedDescription)")
            store.discardEmptyRecording(id: id)
            state = .ready
            notice = "The recording couldn't start. Try again."
        }
        if endedWhileStarting { await stop(because: reasonWhileStarting) }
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
        watchers.forEach { $0.cancel() }
        watchers = []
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
        state = .ready
    }

    // MARK: While recording

    private func listen(to sound: AsyncStream<SoundPiece>) -> Task<Void, Never> {
        // Away from the main actor, so that the picture and the buttons stay smooth.
        Task.detached(priority: .userInitiated) { [weak self] in
            var detector: LiveDetector?
            var heard: Int64 = 0
            for await piece in sound {
                guard !Task.isCancelled else { return }
                var current = detector ?? LiveDetector(sampleRate: piece.sampleRate)
                let update = current.append(piece.samples)
                detector = current
                heard += Int64(piece.samples.count)
                if let update {
                    let sinceBeep = update.beep.map { Double(heard - $0.sampleIndex) / Double(piece.sampleRate) }
                    await self?.show(update, secondsSinceBeep: sinceBeep)
                }
            }
        }
    }

    private func show(_ update: LiveRun, secondsSinceBeep: Double?) {
        guard state == .recording else { return }
        if update.beep != run?.beep {
            beepTime = secondsSinceBeep.map { Date.now.addingTimeInterval(-$0) }
        }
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
        }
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
