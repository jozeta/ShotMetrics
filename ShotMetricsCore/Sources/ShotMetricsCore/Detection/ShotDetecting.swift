/// Finds the beep and the shots in a recording. A trained model can replace the current method behind this.
public protocol ShotDetecting: Sendable {
    /// Measures the sound. Slow, done once per recording.
    func analyse(_ audio: MonoAudio) -> SoundAnalysis

    /// Decides what is a shot. Fast enough to follow a slider.
    /// - Parameters:
    ///   - startingAt: the user's own beep. `nil` uses the best one found.
    ///   - ignoring: sounds the user has deleted. They must not keep a sound close to them from counting.
    ///   - keeping: shots that stay whatever is found. They are a part of `DetectionSettings.shotCount`.
    func pickMarkers(
        from analysis: SoundAnalysis, settings: DetectionSettings, startingAt beep: AudioPosition?,
        ignoring dismissed: [AudioPosition], keeping kept: [Marker]
    ) -> DetectionResult
}

extension ShotDetecting {
    public func pickMarkers(
        from analysis: SoundAnalysis, settings: DetectionSettings, startingAt beep: AudioPosition? = nil
    ) -> DetectionResult {
        pickMarkers(from: analysis, settings: settings, startingAt: beep, ignoring: [], keeping: [])
    }
}

public struct DetectionSettings: Hashable, Sendable, Codable {
    /// 0 only accepts obvious shots, 1 accepts almost any sudden sound.
    public var sensitivity: Double
    /// 0 keeps everything, 1 removes the most quieter sounds that closely follow a shot.
    public var echoFilter: Double
    /// How many shots there were, when the user knows. The least likely are left out, or the most likely of the others
    /// added, until there are that many. Only for one recording.
    public var shotCount: Int?
    /// Those that can be chosen.
    public static let shotCounts = 1...200

    public init(sensitivity: Double = 0.5, echoFilter: Double = 0.5, shotCount: Int? = nil) {
        self.sensitivity = sensitivity
        self.echoFilter = echoFilter
        self.shotCount = shotCount
    }
}

extension DetectionSettings {
    /// A damaged library can hold any number, also those that can't be counted with.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            sensitivity: try values.decode(Double.self, forKey: .sensitivity),
            echoFilter: try values.decode(Double.self, forKey: .echoFilter),
            shotCount: try values.decodeIfPresent(Int.self, forKey: .shotCount).map(Self.possible)
        )
    }

    /// The closest number of shots that can be chosen.
    public static func possible(_ count: Int) -> Int { min(max(count, shotCounts.lowerBound), shotCounts.upperBound) }
}

public struct DetectedSound: Hashable, Sendable {
    public let position: AudioPosition
    /// 0 to 1.
    public let confidence: Double

    public init(position: AudioPosition, confidence: Double) {
        self.position = position
        self.confidence = confidence
    }
}

public struct DetectionResult: Hashable, Sendable {
    public let beep: DetectedSound?
    /// Other tones the user can choose instead, best first.
    public let otherBeeps: [DetectedSound]
    public let shots: [DetectedSound]
    /// Sounds that may be shots. They are shown, but don't count until the user accepts them.
    public let uncertainShots: [DetectedSound]

    public init(
        beep: DetectedSound?, otherBeeps: [DetectedSound], shots: [DetectedSound], uncertainShots: [DetectedSound]
    ) {
        self.beep = beep
        self.otherBeeps = otherBeeps
        self.shots = shots
        self.uncertainShots = uncertainShots
    }
}

/// Detection by signal processing: sudden changes for the shots, a steady tone for the beep.
public struct SignalShotDetector: ShotDetecting {
    /// In seconds. A sound that follows a counted shot more closely than this is offered as uncertain instead.
    private let fastestSplit: Double

    /// - Parameter fastestSplit: the fastest split checked by hand so far is 0.134 s, while many false shots
    ///   come sooner than that after a real one.
    public init(fastestSplit: Double = 0.13) {
        self.fastestSplit = fastestSplit
    }

    public func analyse(_ audio: MonoAudio) -> SoundAnalysis {
        // One damaged value would spread through every calculation that touches it.
        let clean = MonoAudio(samples: audio.samples.map { $0.isFinite ? $0 : 0 }, timeline: audio.timeline)
        return SoundAnalysis(
            timeline: clean.timeline,
            shotCandidates: ShotCandidateFinder(audio: clean).candidates(),
            beepCandidates: BeepFinder(audio: clean).candidates()
        )
    }

    public func pickMarkers(
        from analysis: SoundAnalysis, settings: DetectionSettings, startingAt beep: AudioPosition?,
        ignoring dismissed: [AudioPosition], keeping kept: [Marker]
    ) -> DetectionResult {
        ShotPicker(analysis: analysis, settings: settings, fastestSplit: fastestSplit)
            .pick(startingAt: beep, ignoring: dismissed, keeping: kept)
    }
}
