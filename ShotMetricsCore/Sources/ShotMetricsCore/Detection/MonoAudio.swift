/// The sound of a recording as one channel of samples between -1 and 1.
public struct MonoAudio: Sendable {
    public let samples: [Float]
    public let timeline: AudioTimeline

    public init(samples: [Float], timeline: AudioTimeline) {
        self.samples = samples
        self.timeline = timeline
    }

    public var durationSeconds: Double {
        Double(samples.count) / Double(timeline.sampleRate)
    }

    func position(_ sampleIndex: Int) -> AudioPosition {
        AudioPosition(sampleIndex: Int64(sampleIndex), sampleRate: timeline.sampleRate)
    }
}
