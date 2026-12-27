import Foundation

/// A marker on the timeline that the user can select.
public enum MarkerReference: Hashable, Sendable {
    case beep
    case shot(Shot.ID)
    /// An uncertain sound that doesn't count yet.
    case suggestion(Marker.ID)
}

extension MarkerTrack {
    public func position(of marker: MarkerReference) -> AudioPosition? {
        switch marker {
        case .beep: beep?.position
        case .shot(let id): shots.first { $0.id == id }?.marker.position
        case .suggestion(let id): suggestions.first { $0.id == id }?.position
        }
    }

    public mutating func move(_ marker: MarkerReference, to position: AudioPosition) {
        switch marker {
        case .beep:
            setBeep(at: position)
        case .shot(let id):
            moveShot(id, to: position)
        case .suggestion(let id):
            // Placing it with care means that it counts.
            acceptSuggestion(id)
            moveShot(id, to: position)
        }
    }

    /// The shot made by the sound at a position, if there is one.
    public func shot(at position: AudioPosition) -> Shot.ID? {
        shots.filter { $0.marker.position.isWithin(AudioPosition.sameSoundSeconds, of: position) }
            .min { $0.marker.position.distance(to: position) < $1.marker.position.distance(to: position) }?.id
    }

    /// The beep and the shots in time order. Suggestions are left out, because stepping is for reviewing the run.
    private var stops: [(marker: MarkerReference, position: AudioPosition)] {
        let all = shots.map { (MarkerReference.shot($0.id), $0.marker.position) }
            + (beep.map { [(MarkerReference.beep, $0.position)] } ?? [])
        return all.sorted { $0.1 < $1.1 }.map { (marker: $0.0, position: $0.1) }
    }

    public func marker(after position: AudioPosition) -> MarkerReference? {
        stops.first { $0.position > position }?.marker
    }

    public func marker(before position: AudioPosition) -> MarkerReference? {
        stops.last { $0.position < position }?.marker
    }

    /// The marker under a finger, or `nil` when none is close enough.
    ///
    /// - Parameter preferred: wins when it is about as close, so that a selected marker in a crowd can be moved.
    public func nearestMarker(
        to position: AudioPosition, within seconds: Double, preferring preferred: MarkerReference?
    ) -> MarkerReference? {
        let all = stops + suggestions.map { (marker: .suggestion($0.id), position: $0.position) }
        let closest = all.min { $0.position.distance(to: position) < $1.position.distance(to: position) }
        guard let closest, closest.position.isWithin(seconds, of: position) else { return nil }
        if let preferred, let place = self.position(of: preferred), place.isWithin(seconds, of: position),
           place.distance(to: position) - closest.position.distance(to: position) <= seconds / 4 {
            return preferred
        }
        return closest.marker
    }
}

extension AudioPosition {
    private var seconds: Double { Double(sampleIndex) / Double(sampleRate) }

    func distance(to other: AudioPosition) -> Double {
        abs(seconds - other.seconds)
    }

    /// Never before the start of the track.
    public func moved(byMilliseconds milliseconds: Int) -> AudioPosition {
        let samples = (Double(milliseconds) * Double(sampleRate) / 1_000).rounded()
        return AudioPosition(sampleIndex: max(0, sampleIndex + Int64(samples)), sampleRate: sampleRate)
    }

    /// The closest of `sounds`, or the same position when none is close enough.
    public func snapped(to sounds: [AudioPosition], within seconds: Double) -> AudioPosition {
        sounds.filter { $0.isWithin(seconds, of: self) }.min { $0.distance(to: self) < $1.distance(to: self) } ?? self
    }
}
