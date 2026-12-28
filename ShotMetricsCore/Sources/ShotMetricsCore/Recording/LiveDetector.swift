/// The run so far, while it is being filmed. The full analysis afterwards replaces it.
public struct LiveRun: Hashable, Sendable {
    public let beep: AudioPosition?
    public let shots: [AudioPosition]
    /// The last sound that tells that the run goes on. A shot with the standard settings, also when the user's own don't count it.
    public let lastSign: AudioPosition?

    init(beep: AudioPosition?, shots: [AudioPosition], lastSign: AudioPosition? = nil) {
        self.beep = beep
        self.shots = shots
        self.lastSign = lastSign ?? shots.last
    }

    /// Whether a shot has been fired since. A beep that is heard later, or found somewhere else, is none.
    public func hasNewShot(since before: LiveRun?) -> Bool {
        guard beep != nil, let lastSign else { return false }
        return lastSign != before?.lastSign
    }

    /// From the beep to the last shot.
    public var lastTime: DisplayTime? {
        guard let beep, let last = shots.last else { return nil }
        return DisplayTime(from: beep, to: last)
    }

    /// Time between the two last shots, or from the beep to the first one.
    public var lastSplit: DisplayTime? {
        guard let beep, let last = shots.last else { return nil }
        let lastTime = DisplayTime(from: beep, to: last)
        guard shots.count > 1 else { return lastTime }
        // A difference between rounded times, as in the final result.
        return lastTime - DisplayTime(from: beep, to: shots[shots.count - 2])
    }
}

/// Listens while filming. It runs the normal detector on the latest seconds of sound, so that the count on screen
/// follows the same rules as the result afterwards.
public struct LiveDetector: Sendable {
    /// How much sound is measured again each time. Longer than the longest beep of any timer.
    private static let windowSeconds = 3.0
    /// How often it is measured.
    private static let intervalSeconds = 0.2
    /// A sound can only be judged when its echo has been heard.
    private static let echoSeconds = 0.25

    private let sampleRate: Int
    private let detector = SignalShotDetector()
    private let settings: DetectionSettings
    private var recent: [Float] = []
    /// Where `recent` starts in the whole recording.
    private var recentStart = 0
    private var sinceLastRound = 0
    /// Everything before this has been judged for good.
    private var settledUntil = 0
    private var shotCandidates: [ShotCandidate] = []
    private var beepCandidates: [BeepCandidate] = []

    var bufferedSamples: Int { recent.count }

    public init(sampleRate: Int, settings: DetectionSettings = DetectionSettings()) {
        precondition(sampleRate > 0, "A sample rate must be positive")
        self.settings = settings
        self.sampleRate = sampleRate
    }

    /// - Returns: the run so far when it has been measured again, otherwise `nil`.
    public mutating func append(_ samples: [Float]) -> LiveRun? {
        recent += samples
        sinceLastRound += samples.count
        guard sinceLastRound >= count(Self.intervalSeconds) else { return nil }
        measure()
        sinceLastRound = 0
        let analysis = SoundAnalysis(timeline: timeline, shotCandidates: shotCandidates, beepCandidates: beepCandidates)
        let result = detector.pickMarkers(from: analysis, settings: settings)
        let standard = DetectionSettings()
        let usual = settings == standard ? result : detector.pickMarkers(from: analysis, settings: standard)
        return LiveRun(beep: result.beep?.position, shots: result.shots.map(\.position), lastSign: usual.shots.last?.position)
    }

    private var timeline: AudioTimeline {
        AudioTimeline(sampleRate: sampleRate, trackStartSeconds: 0)
    }

    private func count(_ seconds: Double) -> Int {
        Int(seconds * Double(sampleRate))
    }

    private mutating func measure() {
        let end = recentStart + recent.count
        let found = detector.analyse(MonoAudio(samples: recent, timeline: timeline))
        let settledEnd = end - count(Self.echoSeconds)

        shotCandidates += found.shotCandidates.map { $0.moved(by: recentStart) }.filter {
            $0.position.sampleIndex >= settledUntil && $0.position.sampleIndex < settledEnd
        }
        for beep in found.beepCandidates.map({ $0.moved(by: recentStart) }) {
            add(beep, isCutOff: recentStart > 0 && beep.position.sampleIndex < recentStart + count(0.1))
        }
        beepCandidates = BeepFinder.ranked(beepCandidates)
        settledUntil = max(settledUntil, settledEnd)

        // The next round needs the unsettled part and the sound before it.
        let surplus = recent.count - count(Self.windowSeconds)
        if surplus > 0 {
            recent.removeFirst(surplus)
            recentStart += surplus
        }
    }

    /// The same beep is found in several rounds, and longer each time while it sounds.
    private mutating func add(_ beep: BeepCandidate, isCutOff: Bool) {
        // Only its end is left in the window, and all of it was measured before.
        guard !isCutOff else { return }
        if let known = beepCandidates.firstIndex(where: { $0.position.isWithin(0.1, of: beep.position) }) {
            if beep.durationSeconds >= beepCandidates[known].durationSeconds {
                beepCandidates[known] = beep
            }
        } else {
            beepCandidates.append(beep)
        }
    }
}

extension ShotCandidate {
    fileprivate func moved(by samples: Int) -> ShotCandidate {
        ShotCandidate(
            position: position.moved(by: samples), sharpness: sharpness, brightness: brightness, ringing: ringing,
            ringingLevel: ringingLevel, echo: echo, boom: boom, boomRise: boomRise
        )
    }
}

extension BeepCandidate {
    fileprivate func moved(by samples: Int) -> BeepCandidate {
        BeepCandidate(
            position: position.moved(by: samples), durationSeconds: durationSeconds, frequency: frequency,
            confidence: confidence
        )
    }
}

extension AudioPosition {
    fileprivate func moved(by samples: Int) -> AudioPosition {
        AudioPosition(sampleIndex: sampleIndex + Int64(samples), sampleRate: sampleRate)
    }
}
