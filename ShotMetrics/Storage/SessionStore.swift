import Foundation
import ShotMetricsCore
import SwiftData

/// Saves, loads and deletes sessions, and keeps the database and the video files in step.
@MainActor
final class SessionStore {
    let container: ModelContainer
    private let folders: SessionFolders
    private var context: ModelContext { container.mainContext }

    init(container: ModelContainer, folders: SessionFolders) {
        self.container = container
        self.folders = folders
        // Saves are explicit, so that a failed save is reported to the user instead of happening unseen.
        container.mainContext.autosaveEnabled = false
    }

    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        try ModelContainer(
            for: Schema(versionedSchema: SessionSchemaV1.self),
            migrationPlan: SessionMigrationPlan.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: inMemory)
        )
    }

    func sessions() throws -> [Session] {
        try context.fetch(FetchDescriptor(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
    }

    @discardableResult
    func createSession(id: UUID = UUID(), createdAt: Date = .now, wasRecovered: Bool = false) throws -> Session {
        let session = Session(
            id: id, createdAt: createdAt, wasRecovered: wasRecovered, documentData: try SessionDocument().encoded()
        )
        context.insert(session)
        try saveOrRollBack()
        return session
    }

    /// Adds a complete video to the library by moving it there.
    func addVideo(_ file: URL, filmedAt: Date?) throws -> Session {
        let id = UUID()
        try folders.moveIn(file, for: id)
        do {
            return try createSession(id: id, createdAt: filmedAt ?? .now)
        } catch {
            // The user is told that it failed, so it must not turn up by itself at the next launch.
            if (try? folders.moveToTrash(id)) == true {
                try? folders.removeFromTrash(id)
            }
            throw error
        }
    }

    /// Where to film a new session.
    func newRecording(id: UUID) throws -> URL {
        try folders.createFolder(for: id).appending(path: "\(SessionFolders.originalVideoName).mov")
    }

    func recordedFile(id: UUID) -> URL? {
        try? folders.originalVideo(for: id)
    }

    /// Adds a finished recording to the library. If this fails, the video stays, and the next launch adds it.
    func addRecording(id: UUID) throws -> Session {
        guard try folders.originalVideo(for: id) != nil else { throw CocoaError(.fileNoSuchFile) }
        return try createSession(id: id)
    }

    /// Clears up after a recording that never got a file. Does nothing if there is one.
    func discardEmptyRecording(id: UUID) {
        do {
            // A folder that can't be read may hold a video, so an error means hands off.
            guard try folders.originalVideo(for: id) == nil, try folders.moveToTrash(id) else { return }
            try folders.removeFromTrash(id)
        } catch {
            // An empty folder does no harm, and the next launch ignores it.
        }
    }

    func originalVideo(of session: Session) throws -> URL? {
        try folders.originalVideo(for: session.id)
    }

    func document(of session: Session) throws -> SessionDocument {
        try SessionDocument(data: session.documentData)
    }

    /// Saves everything in one step, so that undo can't leave a part of it behind.
    func save(_ document: SessionDocument, division: Division?, names: RunNames, to session: Session) throws {
        session.division = division
        session.shooter = names.shooter
        session.drill = names.drill
        do {
            try save(document, to: session)
        } catch {
            context.rollback()
            throw error
        }
    }

    func save(_ document: SessionDocument, to session: Session) throws {
        do {
            _ = try self.document(of: session)
        } catch SessionDocument.LoadingError.newerVersion(let version) {
            // Written by a newer version of the app. Saving over it could lose what this version can't read.
            throw SessionDocument.LoadingError.newerVersion(version)
        } catch {
            // A damaged document can't be read by any version, so replacing it is the way to repair the session.
        }
        session.documentData = try document.encoded()
        try saveOrRollBack()
    }

    func delete(_ session: Session) throws {
        let id = session.id
        let didMoveFiles = try folders.moveToTrash(id)
        context.delete(session)
        do {
            try saveOrRollBack()
        } catch {
            // The session is still in the library, so its video has to come back too. If that fails as well, the
            // next launch tries again. The user needs to hear why the delete failed, not about the clean-up.
            if didMoveFiles {
                try? folders.restoreFromTrash(id)
            }
            throw error
        }
        // The session is gone at this point. If its files can't be removed now, the next launch tries again.
        try? folders.removeFromTrash(id)
    }

    /// What a repair at launch achieved.
    struct RecoveryReport {
        var recoveredSessions = 0
        /// Problems with single sessions. The others were still handled.
        var problems: [any Error] = []
    }

    /// Repairs what a crash can leave behind: a half-finished delete is undone or completed, and videos that are
    /// on disk but not in the library are added to it.
    ///
    /// Every session is handled on its own, so that one bad file can't keep the other recordings from coming back.
    func recoverLeftovers() throws -> RecoveryReport {
        var report = RecoveryReport()
        let known = Set(try sessions().map(\.id))

        for id in try folders.trashedSessions() {
            do {
                // A session that is still in the library needs its video back. Any other was deleted on purpose.
                if known.contains(id) {
                    try folders.restoreFromTrash(id)
                } else {
                    try folders.removeFromTrash(id)
                }
            } catch {
                report.problems.append(error)
            }
        }

        for id in try folders.sessionsOnDisk().subtracting(known) {
            do {
                guard let video = try folders.originalVideo(for: id) else { continue }
                let created = try? video.resourceValues(forKeys: [.creationDateKey]).creationDate
                try createSession(id: id, createdAt: created ?? .now, wasRecovered: true)
                report.recoveredSessions += 1
            } catch {
                report.problems.append(error)
            }
        }
        return report
    }

    private func saveOrRollBack() throws {
        do {
            try context.save()
        } catch {
            // Keeps what is on screen the same as what is really stored.
            context.rollback()
            throw error
        }
    }
}
