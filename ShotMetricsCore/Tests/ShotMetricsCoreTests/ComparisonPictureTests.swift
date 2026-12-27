import Foundation
import Testing
@testable import ShotMetricsCore

struct ComparisonLayoutTests {
    private let tall = FrameLayout.Size(width: 1_080, height: 1_920), wide = FrameLayout.Size(width: 1_920, height: 1_080)

    private func layout(
        _ arrangement: ComparisonArrangement, _ first: FrameLayout.Size, _ second: FrameLayout.Size,
        aspect: ExportSettings.Aspect = .original, resolution: ExportSettings.Resolution = .fullHD,
        _ change: (inout ComparisonDocument) -> Void = { _ in }
    ) -> FrameLayout {
        var document = ComparisonDocument()
        document.arrangement = arrangement
        change(&document)
        var settings = ExportSettings(preset: .messaging)
        settings.aspect = aspect
        settings.resolution = resolution
        return FrameLayout(comparing: first, second, document: document, settings: settings)
    }

    @Test func sideBySideShowsBothWhole() {
        let layout = layout(.sideBySide, tall, tall)
        #expect(layout.height == 1_080 && abs(layout.width - 1_215) <= 2)
        #expect(layout.panes.map(\.source) == [0, 1])
        #expect(layout.panes[0].area.x == 0 && layout.panes[1].area.x > layout.panes[0].area.width)
        #expect(abs(layout.panes[1].area.x + layout.panes[1].area.width - Double(layout.width)) < 0.01)
    }

    @Test func stackedPutsTheSecondBelow() {
        let layout = layout(.stacked, wide, wide)
        #expect(layout.width == 1_080 || layout.height == 1_080)
        #expect(layout.panes[0].area.y == 0 && layout.panes[1].area.y > layout.panes[0].area.height)
    }

    @Test(arguments: InsetCorner.allCases)
    func theInsetIsInsideItsCorner(corner: InsetCorner) {
        let layout = layout(.pictureInPicture, tall, wide) { $0.insetCorner = corner }
        #expect(layout.width == 1_080 && layout.height == 1_920)
        let area = layout.panes[1].area
        #expect(area.x > 0 && area.y > 0 && area.x + area.width < 1_080 && area.y + area.height < 1_920)
        #expect((area.x < 200) == [.topLeading, .bottomLeading].contains(corner))
        #expect((area.y < 200) == [.topLeading, .topTrailing].contains(corner))
        #expect(abs(area.width / area.height - 16.0 / 9) < 0.01)
    }

    @Test func theGhostIsMovedTurnedAndEnlarged() {
        let layout = layout(.ghost, wide, wide) {
            $0.ghost = GhostSettings(opacity: 0.4, x: 0.1, y: 0, scale: 1.2, rotation: 5)
        }
        #expect(layout.panes[0].opacity == 1 && layout.panes[1].opacity == 0.4 && layout.panes[1].rotation == 5)
        let picture = layout.panes[1].picture
        #expect(abs(picture.width - 1_920 * 1.2) < 0.01)
        #expect(abs(picture.x + picture.width / 2 - (960 + 192)) < 0.01)
    }

    @Test func swappingChangesWhichPictureIsWhere() {
        #expect(layout(.sideBySide, tall, wide) { $0.swapPlaces() }.panes.map(\.source) == [1, 0])
    }

    @Test func nothingIsEnlargedAndNoVideoIsTooLargeToEncode() {
        let small = layout(.sideBySide, tall, tall, resolution: .ultraHD)
        #expect(small.isLimited && small.height <= 1_920)
        let huge = FrameLayout.Size(width: 3_840, height: 2_160)
        #expect(layout(.sideBySide, huge, huge, resolution: .ultraHD).width <= 3_840)
        for size in [small, layout(.stacked, tall, wide, aspect: .tall)] { #expect(size.width % 2 == 0 && size.height % 2 == 0) }
    }

    @Test(arguments: ComparisonArrangement.allCases, ExportSettings.Aspect.allCases)
    func everyShapeIsFilled(arrangement: ComparisonArrangement, aspect: ExportSettings.Aspect) {
        let layout = layout(arrangement, tall, wide, aspect: aspect)
        for pane in layout.panes {
            #expect(pane.picture.width >= pane.area.width - 0.01 && pane.picture.height >= pane.area.height - 0.01)
        }
    }

    @Test func damagedNumbersAreMadeUsable() {
        let layout = layout(.ghost, .init(width: 0, height: .nan), wide) {
            $0.ghost = GhostSettings(opacity: .nan, x: .infinity, y: -9, scale: 0, rotation: .nan)
        }
        #expect(layout.width >= 2)
        #expect(layout.panes.allSatisfy { $0.picture.width.isFinite && $0.picture.x.isFinite && $0.rotation.isFinite })
    }
}

struct ComparisonOverlayTests {
    /// The first run leads by 0.10 s after one shot, and the second by 0.05 s after two.
    private let runs = ComparedRuns(
        first: comparedRun(comparedDocument([1.5, 2.0]), label: "Kim"),
        second: comparedRun(comparedDocument([1.6, 1.95], beepAt: 5), label: "Robin"),
        timeline: ComparisonTimeline(clips: .init(first: 0...4, second: 4...9), sync: .init(first: 1, second: 5), offset: 0),
        gaps: ShotGaps()
    )

    private func text(_ kind: OverlayElement.Kind, _ side: RunSide, at seconds: Double) -> String? {
        var element = OverlayElement(kind: kind, placement: .init(x: 0.5, y: 0.5, size: 0.1))
        element.side = side
        let scene = OverlayScene(at: seconds, runs: runs, template: OverlayTemplate(name: "", elements: [element]), aspect: .wide)
        guard case .text(let lines)? = scene.items.first?.content else { return nil }
        return lines.map { $0.pieces.filter { !$0.isHidden }.map(\.text).joined() }.joined(separator: "\n")
    }

    @Test func eachElementFollowsItsRun() {
        #expect(text(.shotNumber, .first, at: 2.55) == "1" && text(.shotNumber, .second, at: 2.55) == nil)
        #expect(text(.clock, .first, at: 4) == "2.00" && text(.clock, .second, at: 4) == "1.95")
        #expect(text(.runName, .first, at: 0) == "A  Kim" && text(.runName, .second, at: 0) == "B  Robin")
    }

    /// The lead is known once both have fired the shot.
    @Test func theLeadIsToldWithASymbol() {
        #expect(text(.lead, .first, at: 2.55) == nil)
        #expect(text(.lead, .first, at: 2.6) == "▲ 0.10" && text(.lead, .second, at: 2.6) == "▼ 0.10")
        #expect(text(.lead, .first, at: 3.5) == "▼ 0.05" && text(.lead, .second, at: 3.5) == "▲ 0.05")
    }

    @Test func oneRunHasNoLead() {
        let element = OverlayElement(kind: .lead, placement: .init(x: 0.5, y: 0.5, size: 0.1))
        let scene = OverlayScene(at: 3, run: runs.first, template: OverlayTemplate(name: "", elements: [element]), aspect: .wide)
        #expect(scene.items.isEmpty)
    }

    /// The picture stands still, but what comes and goes in the overlay finishes. Shots that were cut away never happen.
    @Test func theClockOnlyGoesOnWhenNoShotsWereCutAway() {
        #expect(runs.seconds(of: .first, atOutput: 4.8) == 4.8)
        let cut = ComparedRuns(
            first: runs.first, second: runs.second,
            timeline: ComparisonTimeline(clips: .init(first: 0...2.6, second: 4...9), sync: .init(first: 1, second: 5), offset: 0),
            gaps: ShotGaps()
        )
        #expect(cut.seconds(of: .first, atOutput: 4) == 2.6)
    }

    @Test func oldDesignsStillOpenAndBelongToTheFirstRun() throws {
        let element = OverlayElement(kind: .clock, placement: .init(x: 0.5, y: 0.5, size: 0.1))
        let data = try JSONEncoder().encode(element)
        #expect(String(bytes: data, encoding: .utf8)?.contains("side") == false)
        #expect(try JSONDecoder().decode(OverlayElement.self, from: data).side == .first)
        var other = element
        other.side = .second
        #expect(other.duplicated().side == .second)
    }

    @Test(arguments: ComparisonTemplate.allCases, ComparisonArrangement.allCases)
    func theTemplatesTreatBothRunsAlike(template: ComparisonTemplate, arrangement: ComparisonArrangement) {
        let elements = template.template(for: arrangement).elements
        #expect(elements.filter { $0.side == .first }.map(\.kind) == elements.filter { $0.side == .second }.map(\.kind))
        #expect(Set(elements.map(\.id)).count == elements.count)
        #expect(template.template(for: arrangement).isForComparisons)
    }
}
