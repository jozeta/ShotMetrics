/// Compares detected times with the correct ones, over one or more recordings.
public struct DetectionReport: Sendable, Equatable {
    public private(set) var correctShots = 0
    public private(set) var falseShots = 0
    public private(set) var missedShots = 0
    /// How far each correctly found shot was from its real time, in seconds. Positive is late.
    public private(set) var timingErrors: [Double] = []

    public init() {}

    /// Pairs each correct time with the nearest free detection, closest pairs first.
    public mutating func add(detected: [Double], correct: [Double], tolerance: Double) {
        let pairs = correct.indices.flatMap { shot in
            detected.indices.map { (shot: shot, detection: $0, error: detected[$0] - correct[shot]) }
        }
        .filter { abs($0.error) <= tolerance }
        .sorted { abs($0.error) < abs($1.error) }

        var usedShots = Set<Int>(), usedDetections = Set<Int>()
        for pair in pairs where !usedShots.contains(pair.shot) && !usedDetections.contains(pair.detection) {
            usedShots.insert(pair.shot)
            usedDetections.insert(pair.detection)
            timingErrors.append(pair.error)
        }
        correctShots += usedShots.count
        missedShots += correct.count - usedShots.count
        falseShots += detected.count - usedDetections.count
    }

    /// The share of detections that were real shots.
    public var precision: Double {
        share(of: correctShots, in: correctShots + falseShots)
    }

    /// The share of real shots that were found.
    public var recall: Double {
        share(of: correctShots, in: correctShots + missedShots)
    }

    public var largestTimingError: Double {
        timingErrors.map(abs).max() ?? 0
    }

    private func share(of part: Int, in whole: Int) -> Double {
        whole == 0 ? 1 : Double(part) / Double(whole)
    }
}
