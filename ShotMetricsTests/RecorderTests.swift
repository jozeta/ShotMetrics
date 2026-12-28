import Foundation
import ShotMetricsCore
import Testing
@testable import ShotMetrics

@MainActor
final class RecorderTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "RecorderTests-\(UUID())")
    private let folders: SessionFolders
    private let store: SessionStore
    private let camera: FakeCamera
    private var phone = PhoneConditions(freeBytes: { 50_000_000_000 }, isTooHot: { false })
    private let defaults: UserDefaults

    init() throws {
        folders = SessionFolders(root: root)
        store = try SessionStore(container: SessionStore.makeContainer(inMemory: true), folders: folders)
        let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        camera = FakeCamera(video: repository.appending(path: "Fixtures/Synthetic/sample.mov"))
        defaults = try #require(UserDefaults(suiteName: "RecorderTests-\(UUID())"))
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    /// Lets a test change the phone's condition after the recording has started.
    private final class Filming {
        var hasStarted = false
    }

    private func readyRecorder() async -> RecorderModel {
        let signal = SignalModel(player: SilentSignalPlayer(), defaults: defaults)
        let recorder = RecorderModel(camera: camera, store: store, phone: phone, defaults: defaults, signal: signal)
        await recorder.prepare()
        return recorder
    }

    /// Settings and the menu in the camera are two ways to the same choice.
    @Test func filmsAsChosenInSettings() async {
        #expect(CaptureSettings.chosen(in: defaults) == .standard)
        let chosen = CaptureSettings(lens: .wide, resolution: .ultraHD, framesPerSecond: 30)
        CaptureSettings.choose(chosen, in: defaults)
        let recorder = await readyRecorder()
        #expect(recorder.settings == chosen && camera.configured == [chosen])
        await recorder.change(to: .standard)
        #expect(CaptureSettings.chosen(in: defaults) == .standard)
    }

    @Test func soundChoicesAreKept() {
        #expect(DetectionSettings.chosen(in: defaults) == DetectionSettings() && MicrophoneDirection.chosen(in: defaults) == .allAround)
        let indoors = DetectionSettings(sensitivity: 0.3, echoFilter: 0.8)
        DetectionSettings.choose(indoors, in: defaults)
        defaults.set(MicrophoneDirection.towardTheShooter.rawValue, forKey: MicrophoneDirection.key)
        #expect(DetectionSettings.chosen(in: defaults) == indoors && MicrophoneDirection.chosen(in: defaults) == .towardTheShooter)
    }

    /// The user must not believe that the microphone is aimed when it isn't.
    @Test func tellsWhenTheMicrophoneCannotBeAimed() async {
        #expect(await readyRecorder().notice == nil)
        defaults.set(MicrophoneDirection.towardTheShooter.rawValue, forKey: MicrophoneDirection.key)
        #expect(await readyRecorder().notice == nil && camera.microphone == .towardTheShooter)
        camera.canAim = false
        let recorder = await readyRecorder()
        #expect(recorder.notice != nil && recorder.state == .ready)
        // Told once, and the setting says what is true.
        #expect(MicrophoneDirection.chosen(in: defaults) == .allAround)
        #expect(await readyRecorder().notice == nil)
    }

    /// The volume and camera buttons do what the red button does, when they are let go.
    @Test func theButtonsOnThePhoneFilm() async throws {
        let recorder = await readyRecorder()
        await recorder.phoneButton(.began)
        await recorder.phoneButton(.cancelled)
        #expect(recorder.state == .ready)
        await recorder.phoneButton(.ended)
        #expect(recorder.state == .recording && recorder.takesPhoneButtons)
        await recorder.phoneButton(.ended)
        #expect(recorder.state == .ready && recorder.finishedSession != nil)
        // The camera is about to close. A second press would start a recording that nobody saves.
        await recorder.phoneButton(.ended)
        #expect(recorder.state == .ready && !recorder.takesPhoneButtons)
        // If the camera stays open, as when the run couldn't be put in its match, the next one can be ended with them.
        await recorder.start()
        #expect(recorder.finishedSession == nil && recorder.takesPhoneButtons)
        await recorder.phoneButton(.ended)
        #expect(recorder.state == .ready && recorder.finishedSession != nil)
    }

    /// The buttons change the volume as usual meanwhile.
    @Test func aMessageHasToBeReadBeforeTheButtonsFilm() async throws {
        let recorder = await readyRecorder()
        recorder.notice = "Something to read"
        await recorder.phoneButton(.ended)
        #expect(recorder.state == .ready && !recorder.takesPhoneButtons)
        recorder.notice = nil
        #expect(recorder.takesPhoneButtons)
    }

    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<1_000 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(condition())
    }

    @Test func aRecordingBecomesASession() async throws {
        let recorder = await readyRecorder()
        #expect(recorder.state == .ready)
        await recorder.start()
        #expect(recorder.state == .recording)
        try await wait { recorder.run?.shots.count == 4 }
        #expect(recorder.run?.lastSplit?.hundredths == 25)

        await recorder.stop()
        let session = try #require(recorder.finishedSession)
        #expect(try store.sessions().map(\.id) == [session.id])
        #expect(try store.originalVideo(of: session) != nil)
        #expect(!session.wasRecovered)
        #expect(recorder.notice == nil)
    }

    @Test(arguments: [CameraAccess.cameraDenied, .microphoneDenied])
    func aRefusedPermissionIsExplained(access: CameraAccess) async {
        camera.access = access
        let recorder = await readyRecorder()
        #expect(recorder.state == .noAccess(access))
        await recorder.start()
        #expect(recorder.state == .noAccess(access))
        #expect(!camera.isOn)
    }

    @Test func doesNotStartWithoutRoomForARun() async throws {
        phone.freeBytes = { 100_000_000 }
        let recorder = await readyRecorder()
        await recorder.start()
        #expect(recorder.state == .ready)
        #expect(recorder.notice != nil)
        #expect(try folders.sessionsOnDisk().isEmpty)
    }

    @Test func doesNotStartWhenThePhoneIsTooHot() async throws {
        phone.isTooHot = { true }
        let recorder = await readyRecorder()
        await recorder.start()
        #expect(recorder.state == .ready)
        #expect(recorder.notice != nil)
        #expect(try folders.sessionsOnDisk().isEmpty)
    }

    @Test(arguments: [CameraProblem.interrupted, .overheated, .writingFailed])
    func whatWasFilmedIsKeptWhenSomethingInterferes(problem: CameraProblem) async throws {
        let recorder = await readyRecorder()
        await recorder.start()
        camera.causeProblem.yield(problem)
        try await wait { recorder.finishedSession != nil }
        #expect(try store.sessions().count == 1)
        #expect(recorder.notice != nil)
    }

    @Test func stopsBeforeThePhoneIsFullOrTooHot() async throws {
        for (free, hot) in [(Int64(100_000_000), false), (50_000_000_000, true)] {
            let filming = Filming()
            phone = PhoneConditions(
                freeBytes: { filming.hasStarted ? free : 50_000_000_000 }, isTooHot: { filming.hasStarted && hot }
            )
            let recorder = await readyRecorder()
            await recorder.start()
            filming.hasStarted = true
            try await wait { recorder.finishedSession != nil }
            #expect(recorder.notice != nil)
        }
        #expect(try store.sessions().count == 2)
    }

    /// The file is written in pieces, so most of it is usable even if it couldn't be finished.
    @Test func aRecordingThatCouldNotBeFinishedIsStillKept() async throws {
        camera.stopError = CameraError.cannotRecord
        let recorder = await readyRecorder()
        await recorder.start()
        await recorder.stop()
        #expect(recorder.finishedSession != nil)
        #expect(recorder.notice != nil)
    }

    @Test func withNothingRecordedTheUserIsToldAndNothingIsLeft() async throws {
        camera.video = nil
        camera.stopError = CameraError.nothingRecorded
        let recorder = await readyRecorder()
        await recorder.start()
        await recorder.stop()
        #expect(recorder.finishedSession == nil)
        #expect(recorder.state == .ready)
        #expect(recorder.notice != nil)
        #expect(try store.sessions().isEmpty)
        #expect(try folders.sessionsOnDisk().isEmpty)
    }

    /// Leaving the app the moment the recording starts.
    @Test(arguments: [true, false])
    func aStopWhileStartingIsNotForgotten(leavesTheApp: Bool) async throws {
        let recorder = await readyRecorder()
        camera.delay = .milliseconds(100)
        async let start: Void = recorder.start()
        try await wait { recorder.state == .recording }
        if leavesTheApp { await recorder.stopForBackground() } else { await recorder.stop() }
        await start
        try await wait { recorder.finishedSession != nil }
        #expect(recorder.state == .ready)
        #expect((recorder.notice != nil) == leavesTheApp)
    }

    /// Closing the system's permission question makes the app active, which asks for the camera again.
    @Test func gettingReadyTwiceAtOnceSetsUpTheCameraOnce() async {
        camera.delay = .milliseconds(50)
        let signal = SignalModel(player: SilentSignalPlayer(), defaults: defaults)
        let recorder = RecorderModel(camera: camera, store: store, phone: phone, defaults: defaults, signal: signal)
        async let first: Void = recorder.prepare()
        async let second: Void = recorder.prepare()
        _ = await (first, second)
        #expect(recorder.state == .ready)
        #expect(camera.configured.count == 1)
    }

    /// The file stays, but the user must not be told that all is well.
    @Test func aDamagedRecordingIsNotCalledSaved() async throws {
        let damaged = root.appending(path: "damaged.mov")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data(repeating: 7, count: 100).write(to: damaged)
        camera.video = damaged
        camera.stopError = CameraError.cannotRecord
        let recorder = await readyRecorder()
        await recorder.start()
        await recorder.stop()
        let notice = try #require(recorder.notice)
        #expect(notice.key == "The recording was damaged and may not be playable. The file is kept in the library.")
    }

    /// The full analysis has a limit, so a longer recording would never get any times.
    @Test func endsBeforeTheRecordingIsTooLongToAnalyse() async throws {
        let recorder = RecorderModel(camera: camera, store: store, phone: phone, defaults: defaults, maximumSeconds: 1)
        await recorder.prepare()
        await recorder.start()
        try await wait { recorder.finishedSession != nil }
        #expect(recorder.notice != nil)
    }

    @Test func warnsWhenTheMicrophoneGivesNothing() async throws {
        camera.video = nil
        let recorder = await readyRecorder()
        await recorder.start()
        #expect(!recorder.isSilent)
        try await wait { recorder.isSilent }
        await recorder.stop()
        #expect(!recorder.isSilent)
    }

    /// The system may suspend the app as soon as the user leaves it, whatever ends the recording.
    @Test(arguments: [false, true])
    func asksForTimeToFinishUntilTheRecordingIsSaved(cannotStart: Bool) async throws {
        final class Work { var begun = 0, ended = 0 }
        let work = Work()
        phone.beginWork = { work.begun += 1; return { work.ended += 1 } }
        if cannotStart { camera.startError = CameraError.cannotRecord }
        let recorder = await readyRecorder()
        await recorder.start()
        #expect(work.begun == 1)
        #expect(work.ended == (cannotStart ? 1 : 0))
        await recorder.stop()
        #expect(work.ended == 1)
    }

    @Test func stoppingTwiceSavesOnce() async throws {
        let recorder = await readyRecorder()
        await recorder.start()
        async let first: Void = recorder.stop()
        async let second: Void = recorder.stop()
        _ = await (first, second)
        #expect(try store.sessions().count == 1)
    }

    /// The app was closed while filming. The file is in place, so the next launch finds it.
    @Test func aRecordingThatWasCutOffComesBackAtTheNextLaunch() async throws {
        let recorder = await readyRecorder()
        await recorder.start()
        try await camera.stopRecording()
        #expect(try store.sessions().isEmpty)
        #expect(try store.recoverLeftovers().recoveredSessions == 1)
        #expect(try store.sessions().first?.wasRecovered == true)
    }

    @Test func remembersTheSettingsAndAdjustsThemToThePhone() async {
        let recorder = await readyRecorder()
        await recorder.change(to: CaptureSettings(lens: .wide, resolution: .ultraHD, framesPerSecond: 60))
        let possible = CaptureSettings(lens: .wide, resolution: .ultraHD, framesPerSecond: 30)
        #expect(recorder.settings == possible)
        #expect(camera.configured.last == possible)
        #expect(await readyRecorder().settings == possible)
    }
}
