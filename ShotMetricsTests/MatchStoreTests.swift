import Foundation
import ShotMetricsCore
import Testing
@testable import ShotMetrics

@MainActor
struct MatchStoreTests {
    private let store: SessionStore
    private let runs: [Session]

    init() throws {
        let folders = SessionFolders(root: .temporaryDirectory.appending(path: "MatchStoreTests-\(UUID())"))
        let store = try SessionStore(container: SessionStore.makeContainer(inMemory: true), folders: folders)
        runs = try (0..<4).map { try store.createSession(createdAt: Date(timeIntervalSince1970: Double($0) * 1_000)) }
        self.store = store
    }

    @Test func groupsRenamesAndRemoves() throws {
        let match = UUID()
        try store.saveMatch(match, name: "  Spring Cup ", stages: [runs[0].id: 1, runs[1].id: nil])
        #expect(runs[0].match == RunMatch(id: match, name: "Spring Cup") && runs[0].stageNumber == 1)
        #expect(runs[1].matchID == match && runs[1].stageNumber == nil && runs[2].match == nil)

        try store.saveMatch(match, name: "Autumn Cup", stages: [runs[1].id: 2, runs[2].id: 3])
        #expect(runs[0].match == nil && runs[0].stageNumber == nil)
        #expect([runs[1], runs[2]].allSatisfy { $0.matchName == "Autumn Cup" })

        try store.add(runs[3], to: #require(runs[1].match))
        #expect(runs[3].stageNumber == 4)
        try store.setStage(7, of: runs[3])
        #expect(runs[3].record.listName == "Stage 7")
        try store.removeFromMatch(runs[3])
        #expect(runs[3].match == nil)

        try store.ungroup(match)
        #expect(try store.sessions().count == 4 && store.sessions().allSatisfy { $0.match == nil && $0.stageNumber == nil })
    }

    @Test func aMatchNeedsAName() throws {
        #expect(throws: SessionStore.EmptyMatchName.self) { try store.saveMatch(UUID(), name: "  ", stages: [runs[0].id: 1]) }
        #expect(runs[0].match == nil)
    }

    @Test func remembersWhichAreCollapsed() {
        var collapsed = CollapsedMatches()
        let match = UUID()
        collapsed.toggle(match)
        #expect(CollapsedMatches(rawValue: collapsed.rawValue) == collapsed && collapsed.ids == [match])
        collapsed.toggle(match)
        #expect(collapsed.ids.isEmpty && CollapsedMatches(rawValue: "x,,")?.ids == [])
    }
}
