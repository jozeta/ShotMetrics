import Foundation
import ShotMetricsCore
import SwiftData

typealias ComparisonRecord = SessionSchemaV4.ComparisonRecord

extension SessionSchemaV4 {
    /// Two saved runs next to each other. The videos and the shots stay with the runs.
    @Model
    final class ComparisonRecord {
        @Attribute(.unique) private(set) var id: UUID
        var createdAt: Date
        private(set) var firstID: UUID
        private(set) var secondID: UUID
        /// A `ComparisonDocument`. Read and written through `SessionStore`.
        var documentData: Data

        init(id: UUID, createdAt: Date, firstID: UUID, secondID: UUID, documentData: Data) {
            self.id = id
            self.createdAt = createdAt
            self.firstID = firstID
            self.secondID = secondID
            self.documentData = documentData
        }

        func includes(_ session: UUID) -> Bool { firstID == session || secondID == session }
    }
}

/// Saves comparisons. They never change the runs they are about.
extension SessionStore {
    struct SameRun: LocalizedError {
        var errorDescription: String? { String(localized: "A run can't be compared with itself.") }
    }

    /// The newest first.
    func comparisons() throws -> [ComparisonRecord] {
        try context.fetch(FetchDescriptor(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
    }

    /// The one that exists already, whichever of the runs came first, so that nothing is set up twice.
    func compare(_ first: Session, with second: Session) throws -> ComparisonRecord {
        guard first.id != second.id else { throw SameRun() }
        guard !first.videoIsRemoved, !second.videoIsRemoved else { throw CocoaError(.fileNoSuchFile) }
        if let known = try comparisons().first(where: { $0.includes(first.id) && $0.includes(second.id) }) { return known }
        let record = ComparisonRecord(
            id: UUID(), createdAt: .now, firstID: first.id, secondID: second.id, documentData: try ComparisonDocument().encoded()
        )
        context.insert(record)
        try saveOrRollBack()
        return record
    }

    func document(of comparison: ComparisonRecord) throws -> ComparisonDocument {
        try ComparisonDocument(data: comparison.documentData)
    }

    func save(_ document: ComparisonDocument, to comparison: ComparisonRecord) throws {
        do {
            _ = try self.document(of: comparison)
        } catch SessionDocument.LoadingError.newerVersion(let version) {
            // Saving over it could lose what this version can't read.
            throw SessionDocument.LoadingError.newerVersion(version)
        } catch {
            // A damaged one can't be read by any version, so replacing it is the way to repair it.
        }
        comparison.documentData = try document.encoded()
        try saveOrRollBack()
    }

    func delete(_ comparison: ComparisonRecord) throws {
        context.delete(comparison)
        try saveOrRollBack()
    }
}
