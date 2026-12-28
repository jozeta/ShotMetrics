import Foundation
import ShotMetricsCore
import Testing
@testable import ShotMetrics

@MainActor
final class StartSignalModelTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "StartSignalTests-\(UUID())")
    private let store: SessionStore
    private var camera: FakeCamera
    private let player = SilentSignalPlayer()
    private let defaults: UserDefaults
    private var asked: [ClosedRange<Double>] = []
    private var delay = 0.05

    init() throws {
        store = try SessionStore(container: SessionStore.makeContainer(inMemory: true), folders: SessionFolders(root: root))
        let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        camera = FakeCamera(video: repository.appending(path: "Fixtures/Synthetic/sample.mov"))
        defaults = try #require(UserDefaults(suiteName: "StartSignalTests-\(UUID())"))
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    private func readyRecorder(_ settings: StartSignal) async -> RecorderModel {
        let signal = SignalModel(player: player, defaults: defaults) { [unowned self] range in
            asked.append(range)
            return delay
        }
        signal.settings = settings
        let phone = PhoneConditions(freeBytes: { 50_000_000_000 }, isTooHot: { false })
        let recorder = RecorderModel(camera: camera, store: store, phone: phone, defaults: defaults, signal: signal)
        await recorder.prepare()
        return recorder
    }

    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<1_000 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(condition())
    }

    @Test func soundsAfterTheDelayWhileFilming() async throws {
        let recorder = await readyRecorder(StartSignal(isOn: true, delay: .long, parTenths: 55))
        #expect(!camera.isForSignals)
        await recorder.start()
        #expect(recorder.state == .recording && camera.isForSignals)
        #expect(recorder.signal.state == .waiting(isQuiet: false))
        #expect(player.played.isEmpty && asked == [4...8])
        try await wait { recorder.signal.state == .sounded }
        #expect(player.played == [5.5])
        await recorder.stop()
        #expect(player.isStopped && recorder.signal.state == .idle && recorder.finishedSession != nil)
    }

    /// The shooter is alone and can't reach the phone.
    @Test func endsTheFilmingAfterTheLastShot() async throws {
        camera.isLive = true
        let recorder = await readyRecorder(StartSignal(isOn: true, stopSeconds: 3))
        await recorder.start()
        try await wait { recorder.run?.shots.count == 4 }
        #expect(recorder.run?.lastTime?.hundredths == 285 && recorder.state == .recording)
        try await wait { recorder.finishedSession != nil }
        // Nothing went wrong, so there is nothing to read.
        #expect(recorder.notice == nil)
    }

    /// Somebody else's run is over, but the shooter's own hasn't started or has just done so.
    @Test func othersOnTheRangeDoNotEndTheFilming() async throws {
        let (moment, signalNow) = AsyncStream.makeStream(of: Void.self)
        let signal = SignalModel(player: player, defaults: defaults, sleep: { _ in for await _ in moment { return } })
        signal.settings = StartSignal(isOn: true, stopSeconds: 3)
        let phone = PhoneConditions(freeBytes: { 50_000_000_000 }, isTooHot: { false })
        let recorder = RecorderModel(camera: camera, store: store, phone: phone, defaults: defaults, signal: signal)
        await recorder.prepare()
        await recorder.start()
        try await wait { recorder.run?.shots.count == 4 }
        try await Task.sleep(for: .seconds(4.2))
        #expect(recorder.state == .recording && signal.state == .waiting(isQuiet: false))
        signalNow.yield()
        try await wait { signal.state == .sounded }
        try await Task.sleep(for: .seconds(2.2))
        #expect(recorder.state == .recording && recorder.finishedSession == nil)
        await recorder.stop()
    }

    @Test func offTheFilmingIsAsBefore() async {
        let recorder = await readyRecorder(StartSignal(isOn: false, parTenths: 50))
        await recorder.start()
        #expect(recorder.signal.state == .idle && asked.isEmpty && !camera.isForSignals && player.isStopped)
        await recorder.stop()
    }

    @Test func nothingSoundsAfterTheFilmingHasEnded() async throws {
        delay = 0.3
        for ending in 0..<4 {
            // Its stream of problems ends with the recorder that listened to it.
            camera = FakeCamera(video: camera.video)
            let recorder = await readyRecorder(StartSignal(isOn: true))
            await recorder.start()
            #expect(recorder.signal.state == .waiting(isQuiet: false))
            switch ending {
            case 0: await recorder.stop()
            case 1: await recorder.stopForBackground()
            case 2: camera.causeProblem.yield(.interrupted)
            default: await recorder.turnOff()
            }
            try await wait { recorder.signal.state == .idle }
            await recorder.stop()
            #expect(player.isStopped)
            await recorder.turnOff()
        }
        try await Task.sleep(for: .milliseconds(500))
        #expect(player.played.isEmpty)
    }

    /// Stopped before the camera had answered.
    @Test func aStopWhileStartingLeavesNoSignal() async throws {
        let recorder = await readyRecorder(StartSignal(isOn: true))
        camera.delay = .milliseconds(100)
        async let start: Void = recorder.start()
        try await wait { recorder.state == .recording }
        await recorder.stop()
        await start
        try await Task.sleep(for: .milliseconds(200))
        #expect(player.played.isEmpty && recorder.signal.state == .idle && recorder.finishedSession != nil)
    }

    @Test(arguments: [SignalProblem.headphones, .notPlaying])
    func withoutASoundItStillFilms(problem: SignalProblem) async throws {
        player.prepareError = problem
        let recorder = await readyRecorder(StartSignal(isOn: true))
        await recorder.start()
        #expect(recorder.signal.state == .failed(problem) && recorder.state == .recording)
        try await wait { recorder.run?.shots.count == 4 }
        await recorder.stop()
        #expect(recorder.finishedSession != nil)
    }

    /// Headphones that are taken out stop the player, and then the shooter waits for a signal that never comes.
    @Test func aLostParSignalIsTold() async throws {
        let recorder = await readyRecorder(StartSignal(isOn: true, parTenths: 300))
        await recorder.start()
        try await wait { recorder.signal.state == .sounded }
        player.whenInterrupted?()
        #expect(recorder.signal.state == .failed(.parLost) && recorder.state == .recording)
        await recorder.stop()
        #expect(recorder.finishedSession != nil)
    }

    @Test func aStoppedPlayerIsNothingToTellWithoutAParSignal() async throws {
        let recorder = await readyRecorder(StartSignal(isOn: true))
        await recorder.start()
        try await wait { recorder.signal.state == .sounded }
        player.whenInterrupted?()
        #expect(recorder.signal.state == .sounded)
        await recorder.stop()
    }

    @Test func aLowVolumeIsPointedOut() async {
        player.isQuiet = true
        let recorder = await readyRecorder(StartSignal(isOn: true))
        await recorder.start()
        #expect(recorder.signal.state == .waiting(isQuiet: true))
        await recorder.stop()
    }

    @Test func remembersTheSettings() {
        let chosen = StartSignal(isOn: true, delay: .short, parTenths: 32)
        #expect(SignalModel(player: player, defaults: defaults).settings == StartSignal())
        SignalModel(player: player, defaults: defaults).settings = chosen
        #expect(SignalModel(player: player, defaults: defaults).settings == chosen)
    }
}
