import Foundation
import ShotMetricsCore

/// What the free version has a few of at the same time.
extension SessionStore {
    /// The pictures of the user's own that overlays and templates show. One that is left behind in the folder isn't used.
    func picturesInUse(templates: [OverlayTemplate]) throws -> Set<UUID> { Set(try pictureUses(templates)) }

    /// How many pictures there would be next to a new one that takes the place of another. That one only makes room if nothing else
    /// shows it.
    func picturesKept(replacing replaced: UUID?, templates: [OverlayTemplate]) throws -> Int {
        let uses = try pictureUses(templates)
        let isLast = uses.count { $0 == replaced } == 1
        return Set(uses).count - (isLast ? 1 : 0)
    }

    /// One for each overlay that shows a picture.
    private func pictureUses(_ templates: [OverlayTemplate]) throws -> [UUID] {
        // One that can't be read says nothing about its pictures, and must not stop anybody.
        let runs = try sessions().compactMap { (try? document(of: $0))?.overlay }
        let compared = try comparisons().flatMap { (try? document(of: $0))?.ownOverlays ?? [] }
        return (runs + compared + templates).flatMap { Set($0.elements.compactMap(\.imageID)) }
    }

    /// Those that are set up with shooters, and those that runs were grouped in by hand.
    static func matchCount(_ sessions: [Session], _ matches: [MatchRecord]) -> Int {
        Set(sessions.compactMap(\.matchID) + matches.map(\.id)).count
    }
}
