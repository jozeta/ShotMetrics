import AVFoundation
import ShotMetricsCore

/// Plays the start and par signals. A silent one stands in for it in tests.
@MainActor
protocol SignalPlaying: AnyObject {
    /// The phone's volume is so low that the signals can hardly be heard.
    var isQuiet: Bool { get }
    /// Called when the phone has stopped the player, for example because headphones were connected.
    var whenInterrupted: (() -> Void)? { get set }
    /// Gets everything that takes time out of the way. The sound must already be set up for filming.
    func prepare() throws
    /// - Parameter par: seconds after the start signal.
    func play(par: Double?) throws
    /// Also stops what is still to come.
    func stop()
}

enum SignalProblem: Error {
    case headphones, notPlaying
    /// The start signal sounded, but the par signal won't.
    case parLost
}

@MainActor
final class SignalPlayer: SignalPlaying {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    var whenInterrupted: (() -> Void)?
    private var changes: Task<Void, Never>?

    init() {
        engine.attach(node)
    }

    var isQuiet: Bool { AVAudioSession.sharedInstance().outputVolume < 0.5 }

    func prepare() throws {
        let route = AVAudioSession.sharedInstance().currentRoute.outputs
        // Not in the loudspeaker, the signal wouldn't be in the recording either, and there would be no times.
        guard route.contains(where: { $0.portType == .builtInSpeaker }) else {
            let isEarpiece = route.isEmpty || route.contains { $0.portType == .builtInReceiver }
            throw isEarpiece ? SignalProblem.notPlaying : .headphones
        }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 1) else {
            throw SignalProblem.notPlaying
        }
        engine.connect(node, to: engine.mainMixerNode, format: format)
        try engine.start()
        let notices = NotificationCenter.default.notifications(named: .AVAudioEngineConfigurationChange, object: engine).map { _ in }
        changes = Task { [weak self] in
            for await _ in notices {
                guard let self else { return }
                if !engine.isRunning { whenInterrupted?() }
            }
        }
    }

    func play(par: Double?) throws {
        // The engine stops by itself when the headphones are taken out, for example. Playing then would crash.
        guard engine.isRunning, let start = buffer(SignalSound.start(sampleRate: Int(Self.sampleRate))) else {
            throw SignalProblem.notPlaying
        }
        // Both on the player's own clock, so that the time between them is exact.
        node.scheduleBuffer(start, at: AVAudioTime(sampleTime: 0, atRate: Self.sampleRate))
        if let par, let sound = buffer(SignalSound.par(sampleRate: Int(Self.sampleRate))) {
            let time = AVAudioFramePosition((par - SignalSound.swellSeconds) * Self.sampleRate)
            node.scheduleBuffer(sound, at: AVAudioTime(sampleTime: time, atRate: Self.sampleRate))
        }
        node.play()
    }

    func stop() {
        changes?.cancel()
        changes = nil
        node.stop()
        engine.stop()
    }

    private static let sampleRate = 48_000.0

    private func buffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return nil }
        for (index, sample) in samples.enumerated() { channel[index] = sample }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        return buffer
    }
}

#if DEBUG
/// Remembers what it was asked to play, without a sound.
@MainActor
final class SilentSignalPlayer: SignalPlaying {
    var isQuiet = false
    var whenInterrupted: (() -> Void)?
    var prepareError: (any Error)?
    private(set) var played: [Double?] = []
    private(set) var isStopped = true

    func prepare() throws {
        if let prepareError { throw prepareError }
        isStopped = false
    }

    func play(par: Double?) throws { played.append(par) }
    func stop() { isStopped = true }
}
#endif
