import Foundation
import ShotMetricsCore

extension Session {
    /// Without times, nothing would be left of it.
    var canLoseVideo: Bool { !videoIsRemoved && result.total != nil }
}

extension SessionStore {
    struct NothingLeft: LocalizedError {
        var errorDescription: String? { String(localized: "Open the session first, so that its times are found.") }
    }

    func delete(_ session: Session) throws {
        try removeFiles(of: session) { context.delete(session) }
    }

    /// Frees the space of the video. Everything else about the run stays.
    func removeVideo(of session: Session) throws {
        guard session.canLoseVideo else { throw NothingLeft() }
        try removeFiles(of: session) { session.videoIsRemoved = true }
    }

    func hasComparisons(_ session: Session) -> Bool {
        (try? comparisons().contains { $0.includes(session.id) }) == true
    }

    /// - Parameter change: what is saved together with it.
    private func removeFiles(of session: Session, _ change: () -> Void) throws {
        let id = session.id
        // Half a comparison is nothing to look at.
        let comparisons = try comparisons().filter { $0.includes(id) }
        let didMoveFiles = try folders.moveToTrash(id)
        comparisons.forEach(context.delete)
        change()
        do {
            try saveOrRollBack()
        } catch {
            // The video is still needed, so it has to come back. If that fails as well, the next launch tries again. The user
            // needs to hear why the change failed, not about the clean-up.
            if didMoveFiles { try? folders.restoreFromTrash(id) }
            throw error
        }
        // The change is saved at this point. If the files can't be removed now, the next launch tries again.
        try? folders.removeFromTrash(id)
    }

    /// Only at launch, when no comment can be brought back by undo any more.
    func removeUnusedVoices(of session: Session) throws {
        // A document that can't be read may still need them.
        guard try !folders.voices(of: session.id).isEmpty, let document = try? document(of: session) else { return }
        try folders.removeVoices(of: session.id, except: Set((document.voice ?? []).map(\.id)))
    }
}
