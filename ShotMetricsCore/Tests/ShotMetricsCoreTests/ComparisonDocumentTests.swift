import Foundation
import Testing
@testable import ShotMetricsCore

struct ComparisonDocumentTests {
    @Test func keepsEverythingAndRefusesWhatItCantRead() throws {
        var document = ComparisonDocument()
        document.arrangement = .ghost
        document.ghost.rotation = 3
        document.sync = .shots(first: UUID(), second: UUID())
        document.offset = -0.03
        document.sound = .both
        document.gaps.insert(before: UUID(), in: .second)
        document.setOverlay(ComparisonTemplate.latestShots.template(for: .ghost))
        #expect(try ComparisonDocument(data: document.encoded()) == document)
        #expect(throws: SessionDocument.LoadingError.newerVersion(99)) { try ComparisonDocument(data: Data(#"{"version":99}"#.utf8)) }
        #expect(throws: SessionDocument.LoadingError.damaged) { try ComparisonDocument(data: Data("x".utf8)) }
    }

    @Test func eachArrangementHasAnOverlayOfItsOwn() {
        var document = ComparisonDocument()
        let standard = document.overlay
        document.setOverlay(OverlayTemplate(name: "Mine", elements: []))
        document.arrangement = .stacked
        #expect(document.overlay.elements.count == standard.elements.count && document.overlay != standard)
        document.arrangement = .sideBySide
        #expect(document.overlay.name == "Mine")
    }

    /// What belongs to a run follows it to the other side.
    @Test func swappingPlacesMovesTheTextsToo() {
        var document = ComparisonDocument()
        let before = document.overlay.elements.map(\.side)
        document.swapPlaces()
        #expect(document.isSwapped && document.overlay.elements.map(\.side) == before.map(\.other))
        document.setOverlay(document.overlay)
        document.swapPlaces()
        #expect(!document.isSwapped && document.overlay.elements.map(\.side) == before)
    }

    @Test func syncsOnTheBeepOrAShotAndOtherwiseOnTheStart() {
        let first = comparedDocument([1.0, 2.0]), second = comparedDocument([1.5, 2.5], beepAt: 5)
        var document = ComparisonDocument()
        #expect(document.syncPoints(first: comparedRun(first), second: comparedRun(second)) == .init(first: 1, second: 5))
        document.sync = .shots(first: first.markers.shots[1].id, second: second.markers.shots[0].id)
        #expect(document.syncPoints(first: comparedRun(first), second: comparedRun(second)) == .init(first: 3, second: 6.5))
        // The shot was deleted since.
        document.sync = .shots(first: UUID(), second: second.markers.shots[0].id)
        #expect(document.syncPoints(first: comparedRun(first), second: comparedRun(second)) == .init(first: 1, second: 5))
        let silent = comparedRun(comparedDocument([], hasBeep: false))
        #expect(document.syncPoints(first: comparedRun(first), second: silent) == nil)
    }
}
