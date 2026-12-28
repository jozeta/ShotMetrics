import Foundation

extension MarkerTrack {
    /// Fills in the result of a detection.
    ///
    /// Only markers the user hasn't touched are replaced. Everything moved, added, scored or deleted stays as the
    /// user left it, so detection can run again at any time.
    public mutating func apply(_ result: DetectionResult) {
        if beep == nil || beep?.origin == .detected {
            beep = result.beep.map {
                Marker(position: $0.position, confidence: $0.confidence, origin: .detected)
            }
        }

        let kept = shotsLeftAlone
        // Both where a shot is now and where it was once detected.
        let taken = dismissedDetections + kept.flatMap { [$0.marker.position, $0.marker.detectedPosition].compactMap(\.self) }
        func isNew(_ sound: DetectedSound) -> Bool {
            !taken.contains { $0.isWithin(AudioPosition.sameSoundSeconds, of: sound.position) }
        }
        // A sound found before keeps its identity, so lists on screen don't jump.
        let known = Dictionary(
            (shots.map(\.marker) + suggestions).map { ($0.position, $0.id) }, uniquingKeysWith: { first, _ in first }
        )
        func marker(for sound: DetectedSound) -> Marker {
            Marker(
                id: known[sound.position] ?? UUID(), position: sound.position, confidence: sound.confidence,
                origin: .detected
            )
        }
        replaceShots(kept + result.shots.filter(isNew).map { Shot(marker: marker(for: $0)) })
        suggestions = result.uncertainShots.filter(isNew).map(marker)
    }

    /// What the user has moved, added or scored.
    public var shotsLeftAlone: [Shot] {
        shots.filter { $0.marker.origin != .detected || $0.score != nil }
    }

    /// The user confirms that an uncertain sound was a shot.
    public mutating func acceptSuggestion(_ id: Marker.ID) {
        guard let index = suggestions.firstIndex(where: { $0.id == id }) else { return }
        var marker = suggestions.remove(at: index)
        marker.confirm()
        replaceShots(shots + [Shot(marker: marker)])
    }

    public mutating func dismissSuggestion(_ id: Marker.ID) {
        guard let index = suggestions.firstIndex(where: { $0.id == id }) else { return }
        dismissedDetections.append(suggestions.remove(at: index).position)
    }
}

extension AudioPosition {
    /// Detections this close together are the same sound. Less than half the fastest split.
    static let sameSoundSeconds = 0.03

    func isWithin(_ seconds: Double, of other: AudioPosition) -> Bool {
        let distance = Double(sampleIndex) / Double(sampleRate) - Double(other.sampleIndex) / Double(other.sampleRate)
        return abs(distance) <= seconds
    }
}
