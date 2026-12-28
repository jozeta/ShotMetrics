import Foundation

/// One shot in a run, with its score once the user has given it one.
public struct Shot: Hashable, Sendable, Codable, Identifiable {
    public fileprivate(set) var marker: Marker
    /// `nil` means not scored yet, which is a valid state.
    public fileprivate(set) var score: ShotScore?

    public var id: UUID { marker.id }

    public init(marker: Marker, score: ShotScore? = nil) {
        self.marker = marker
        self.score = score
    }
}

/// All markers of a run. Shots are always in time order, so a shot's number follows from its place.
public struct MarkerTrack: Hashable, Sendable, Codable {
    public internal(set) var beep: Marker?
    public private(set) var shots: [Shot]
    /// Where the user deleted shots that the analysis had found. A new analysis must not bring them back unasked.
    public internal(set) var dismissedDetections: [AudioPosition]
    /// Sounds that may be shots. They have no number or time until the user accepts them.
    public internal(set) var suggestions: [Marker]

    public init(beep: Marker? = nil, shots: [Shot] = []) {
        self.beep = beep
        self.shots = shots.sorted { $0.marker.position < $1.marker.position }
        dismissedDetections = []
        suggestions = []
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Going through the normal initialiser restores the time order whatever the file says. Every shot is in it once.
        var seen: Set<Shot.ID> = []
        self.init(
            beep: try container.decodeIfPresent(Marker.self, forKey: .beep),
            shots: try container.decode([Shot].self, forKey: .shots).filter { seen.insert($0.id).inserted }
        )
        dismissedDetections = try container.decode([AudioPosition].self, forKey: .dismissedDetections)
        // Absent in sessions saved before suggestions existed.
        suggestions = try container.decodeIfPresent([Marker].self, forKey: .suggestions) ?? []
    }

    public mutating func setBeep(at position: AudioPosition) {
        if beep == nil {
            beep = Marker(position: position, origin: .added)
        } else {
            beep?.move(to: position)
        }
    }

    @discardableResult
    public mutating func addShot(at position: AudioPosition) -> Shot.ID {
        let shot = Shot(marker: Marker(position: position, origin: .added))
        shots.append(shot)
        sortShots()
        dropSuggestions(at: position)
        return shot.id
    }

    public mutating func moveShot(_ id: Shot.ID, to position: AudioPosition) {
        guard let index = index(of: id) else { return }
        shots[index].marker.move(to: position)
        sortShots()
        dropSuggestions(at: position)
    }

    public mutating func removeShot(_ id: Shot.ID) {
        guard let index = index(of: id) else { return }
        if let detected = shots[index].marker.detectedPosition {
            dismissedDetections.append(detected)
        }
        shots.remove(at: index)
    }

    public mutating func setScore(_ score: ShotScore?, for id: Shot.ID) {
        guard let index = index(of: id) else { return }
        shots[index].score = score
    }

    mutating func replaceShots(_ newShots: [Shot]) {
        shots = newShots
        sortShots()
    }

    /// A sound that has become a shot is no longer in doubt.
    private mutating func dropSuggestions(at position: AudioPosition) {
        suggestions.removeAll { $0.position.isWithin(AudioPosition.sameSoundSeconds, of: position) }
    }

    private func index(of id: Shot.ID) -> Int? {
        shots.firstIndex { $0.id == id }
    }

    private mutating func sortShots() {
        shots.sort { $0.marker.position < $1.marker.position }
    }

    private enum CodingKeys: String, CodingKey {
        case beep, shots, dismissedDetections, suggestions
    }
}
