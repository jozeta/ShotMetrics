/// The slow part of detection: everything measured in a recording's sound. Saved, so that the sliders can pick
/// markers from it again and again without reading the sound.
public struct SoundAnalysis: Hashable, Sendable, Codable {
    public let timeline: AudioTimeline
    /// In time order.
    public let shotCandidates: [ShotCandidate]
    /// Best first.
    public let beepCandidates: [BeepCandidate]

    public init(timeline: AudioTimeline, shotCandidates: [ShotCandidate], beepCandidates: [BeepCandidate]) {
        self.timeline = timeline
        self.shotCandidates = shotCandidates
        self.beepCandidates = beepCandidates
    }
}

/// A sudden sound that may be a shot, with what was measured around it. Levels are in decibels.
public struct ShotCandidate: Hashable, Sendable, Codable {
    public let position: AudioPosition
    /// How much the high tones jumped, compared with just before. Independent of the recording's volume.
    public let sharpness: Float
    /// How loud the high tones were right after the start.
    public let brightness: Float
    /// How much of the jump was left 60 to 100 ms later. A shot rings on, a click is gone.
    public let ringing: Float
    /// How loud the high tones still were 60 to 100 ms later.
    public let ringingLevel: Float
    /// How loud each band of tones was 60 to 100 ms later, from low to high. This is mostly the echo of the place,
    /// which a shot fills and a noise close to the microphone doesn't.
    public let echo: [Float]
    /// How loud the low tones were 30 to 80 ms later.
    public let boom: Float
    /// How much the low tones rose, compared with just before.
    public let boomRise: Float

    public init(
        position: AudioPosition, sharpness: Float, brightness: Float, ringing: Float, ringingLevel: Float,
        echo: [Float], boom: Float, boomRise: Float
    ) {
        self.position = position
        self.sharpness = sharpness
        self.brightness = brightness
        self.ringing = ringing
        self.ringingLevel = ringingLevel
        self.echo = echo
        self.boom = boom
        self.boomRise = boomRise
    }
}

/// A steady tone that may be the shot timer.
public struct BeepCandidate: Hashable, Sendable, Codable {
    public let position: AudioPosition
    public let durationSeconds: Double
    public let frequency: Double
    /// 0 to 1.
    public let confidence: Double

    public init(position: AudioPosition, durationSeconds: Double, frequency: Double, confidence: Double) {
        self.position = position
        self.durationSeconds = durationSeconds
        self.frequency = frequency
        self.confidence = confidence
    }
}
