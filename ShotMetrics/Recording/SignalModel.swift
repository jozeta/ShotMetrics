import Foundation
import Observation
import os
import ShotMetricsCore

/// The app's own start signal: its settings, and the wait for it while filming. Whatever happens to it, the filming goes on.
@MainActor
@Observable
final class SignalModel {
    enum State: Equatable {
        case idle
        /// The beep is about to come. Exactly when is a secret.
        case waiting(isQuiet: Bool)
        case sounded
        case failed(SignalProblem)
    }

    private(set) var state = State.idle
    var settings: StartSignal {
        didSet {
            guard settings != oldValue, let data = try? JSONEncoder().encode(settings) else { return }
            defaults.set(data, forKey: Self.settingsKey)
        }
    }

    private let player: any SignalPlaying
    private let defaults: UserDefaults
    private let chooseDelay: (ClosedRange<Double>) -> Double
    private let sleep: (Double) async -> Void
    private let log = Logger(subsystem: "app.shotmetrics", category: "signal")
    private var wait: Task<Void, Never>?
    /// When the start signal of this recording was heard.
    private(set) var soundedAt: Date?
    /// When the par signal has been heard. Until then it can be lost.
    private var parEnds: Date?

    private static let settingsKey = "startSignal"

    init(
        player: any SignalPlaying, defaults: UserDefaults = .standard,
        chooseDelay: @escaping (ClosedRange<Double>) -> Double = { .random(in: $0) },
        sleep: @escaping (Double) async -> Void = { try? await Task.sleep(for: .seconds($0)) }
    ) {
        self.player = player
        self.defaults = defaults
        self.chooseDelay = chooseDelay
        self.sleep = sleep
        let saved = defaults.data(forKey: Self.settingsKey)
        settings = saved.flatMap { try? JSONDecoder().decode(StartSignal.self, from: $0) } ?? StartSignal()
        player.whenInterrupted = { [weak self] in self?.playerStopped() }
    }

    /// Called when the camera has started filming.
    func start() {
        guard settings.isOn else { return }
        do {
            try player.prepare()
        } catch {
            fail(error)
            return
        }
        state = .waiting(isQuiet: player.isQuiet)
        let delay = chooseDelay(settings.delayRange), par = settings.parSeconds
        wait = Task { [weak self, sleep] in
            await sleep(delay)
            guard !Task.isCancelled else { return }
            self?.sound(par: par)
        }
    }

    /// The time that the shooter has isn't up yet.
    var isParComing: Bool { parEnds.map { $0 > .now } ?? false }

    private func sound(par: Double?) {
        do {
            try player.play(par: par)
            state = .sounded
            soundedAt = .now
            parEnds = par.map { Date.now.addingTimeInterval($0 + 0.5) }
        } catch {
            fail(error)
        }
    }

    /// Before the start signal, playing it fails and is told then.
    private func playerStopped() {
        guard state == .sounded, let parEnds, parEnds > .now else { return }
        fail(SignalProblem.parLost)
    }

    private func fail(_ error: any Error) {
        log.error("The start signal could not be played: \(error.localizedDescription)")
        player.stop()
        state = .failed(error as? SignalProblem ?? .notPlaying)
    }

    /// Also stops a signal that is sounding, and the par signal that was to come.
    func cancel() {
        wait?.cancel()
        wait = nil
        parEnds = nil
        soundedAt = nil
        guard state != .idle else { return }
        player.stop()
        state = .idle
    }
}
