import Foundation
import Testing
@testable import ShotMetricsCore

struct StandardFontTests {
    private func font(_ kind: OverlayElement.Kind, in template: OverlayTemplate) -> OverlayStyle.Font? {
        template.elements.first { $0.kind == kind }?.style.font
    }

    @Test func numbersAndTextsGetTheirOwnFont() {
        var chosen = OverlayElement(kind: .split, placement: .init(x: 0, y: 0, size: 0.1))
        chosen.style.font = .serif
        var template = BuiltInTemplate.broadcast.template
        template.elements.removeAll { $0.kind == .split }
        template.elements.append(chosen)
        let styled = template.using(OverlayFonts(numbers: .rounded, texts: .futura))
        #expect(font(.clock, in: styled) == .rounded && font(.shotNumber, in: styled) == .rounded)
        #expect(font(.shooter, in: styled) == .futura)
        #expect(OverlayElement.new(.runName).using(OverlayFonts(numbers: .rounded, texts: .futura)).style.font == .futura)
        // Somebody chose this one.
        #expect(font(.split, in: styled) == .serif)
        #expect(template.using(OverlayFonts()) == template)
        for picture in [OverlayElement.new(.logo), .new(.icon)] {
            #expect(picture.using(OverlayFonts(numbers: .menlo, texts: .menlo)) == picture)
        }
    }
}

struct OverlayLookTests {
    private func scene(_ element: OverlayElement, at seconds: Double, beep: Bool = true) -> OverlayScene.Item? {
        OverlayScene(
            at: seconds, run: makeRun(beep: beep), template: scored([element]), aspect: .tall
        ).items.first
    }

    private func lines(_ item: OverlayScene.Item?) -> [OverlayScene.Line] {
        guard case .text(let lines)? = item?.content else { return [] }
        return lines
    }

    /// The beep is at 1 s.
    @Test func countsDownToTheBeep() {
        var element = OverlayElement(kind: .countdown, placement: .init(x: 0.5, y: 0.5, size: 0.3))
        func text(at seconds: Double) -> String? { lines(scene(element, at: seconds)).first?.pieces.first?.text }
        #expect(element.countdownSeconds == 3)
        #expect(text(at: 0) == "1")
        #expect(text(at: -0.01) == "2")
        #expect(text(at: -2) == "3")
        #expect(text(at: -2.01) == nil)
        #expect(text(at: 0.99) == "1")
        #expect(text(at: 1) == nil && text(at: 5) == nil)
        element.countdownSeconds = 5
        #expect(text(at: -3.5) == "5")
        #expect(scene(element, at: 0, beep: false) == nil)
        // It has a time of its own, whatever the element was set to.
        element.showing = .fromBeep
        #expect(text(at: 0.5) == "1")
        // Every number pops.
        element.animation = .pop
        #expect((scene(element, at: 0.02)?.scale ?? 0) > 1.1)
        #expect(scene(element, at: 0.5)?.scale == 1)
    }

    private func texts(_ lines: [OverlayScene.Line]) -> [String] {
        lines.map { $0.pieces.filter { !$0.isHidden }.map(\.text).joined() }
    }

    /// Newest on top, each with its time and its split, and fading downwards.
    @Test func theListHasTheNewestShotFirst() {
        var element = OverlayElement(kind: .splitList, placement: .init(x: 0.5, y: 0.5, size: 0.1))
        element.isFeed = true
        let empty = lines(scene(element, at: 2)).filter { !$0.isHidden }
        #expect(empty.isEmpty)
        let two = lines(scene(element, at: 2.8))
        // The first shot has no split, only a time.
        #expect(texts(two).map { $0.trimmingCharacters(in: .whitespaces) } == ["Shot 2  1,75  +0,25  C", "Shot 1  1,50    A", ""])
        #expect(two[0].opacity == 1 && two[1].opacity < 1 && two[1].opacity >= 0.45)
        element.maximumLines = 2
        #expect(texts(lines(scene(element, at: 20))).map { $0.prefix(6) } == ["Shot 3", "Shot 2"])
    }

    /// A shot without a score must not push its times into the column of the scores.
    @Test func everyRowHasRoomForAScore() {
        var element = OverlayElement(kind: .splitList, placement: .init(x: 0.5, y: 0.5, size: 0.1))
        element.isFeed = true
        #expect(lines(scene(element, at: 20)).map { $0.pieces.filter { $0.role == .score }.count } == [1, 1, 1])
        #expect(lines(scene(element, at: 20))[0].pieces.last?.isHidden == true)
    }

    @Test func theFactsFollowTheRun() {
        let element = OverlayElement(kind: .facts, placement: .init(x: 0.5, y: 0.5, size: 0.1))
        #expect(texts(lines(scene(element, at: 0))) == ["Total: 0,00", "Shots: 0", "Best split: 0,00", "First shot: 0,00"])
        // The time to the first shot is no split.
        #expect(texts(lines(scene(element, at: 2.6))) == ["Total: 1,50", "Shots: 1", "Best split: 0,00", "First shot: 1,50"])
        #expect(texts(lines(scene(element, at: 20))) == ["Total: 11,20", "Shots: 3", "Best split: 0,25", "First shot: 1,50"])
        #expect(scene(element, at: 5, beep: false) == nil)
    }

    /// White and lime text, with a dark grey box only where there are several lines or small letters.
    @Test func theTemplatesShareOneLook() {
        for template in BuiltInTemplate.allCases {
            for element in template.template.elements {
                #expect([.white, .lime].contains(element.style.textColour))
                #expect([.clear, .slate].contains(element.style.background))
                // Either a box or a shadow makes it readable on any picture.
                #expect(element.style.hasShadow == (element.style.background == .clear))
                if element.kind == .clock { #expect(element.style.background == .clear) }
            }
            // Only the designs that are about the score start with it.
            let hasTotals = template.template.elements.contains { [.points, .hitFactor].contains($0.kind) }
            #expect(template.template.showsScores == hasTotals)
        }
        #expect(BuiltInTemplate.allCases.count == 15)
        let standard = BuiltInTemplate.splitList.template.elements
        #expect(standard.map(\.kind) == [.facts, .clock, .splitList])
        #expect(standard.map(\.style.background) == [.slate, .clear, .slate])
    }

    @Test func theBestSplitIsLime() {
        var element = OverlayElement(kind: .splitList, placement: .init(x: 0.5, y: 0.5, size: 0.1))
        element.isFeed = true
        let marked = lines(scene(element, at: 20)).flatMap(\.pieces).filter { $0.colour == .lime && !$0.isHidden }
        #expect(marked.map(\.text) == ["+0,25"])
        // On a light box lime can't be read, so it gets the colour of the text.
        element.style.background = .white
        #expect(lines(scene(element, at: 20)).flatMap(\.pieces).allSatisfy { $0.colour != .lime })
    }

    @Test func theFactsPopWithEveryShot() {
        var element = OverlayElement(kind: .facts, placement: .init(x: 0.5, y: 0.5, size: 0.1))
        element.animation = .pop
        #expect((scene(element, at: 2.76)?.scale ?? 0) > 1.1)
        #expect(scene(element, at: 2.74)?.scale == 1)
    }

    /// Leaving the date out of the file doesn't help when it is in the picture.
    @Test func theDateInThePictureIsKnown() {
        var template = BuiltInTemplate.everything.template
        #expect(template.showsDate && !BuiltInTemplate.splitList.template.showsDate)
        for index in template.elements.indices where template.elements[index].kind == .date { template.elements[index].isHidden = true }
        #expect(!template.showsDate)
    }

    /// Splits of the made-up run: 0.25 and 9.45.
    @Test func theFactsCanBeChosen() {
        var element = OverlayElement(kind: .facts, placement: .init(x: 0.5, y: 0.5, size: 0.1))
        #expect(element.facts == [.total, .shots, .bestSplit, .firstShot])
        element.facts = [.slowestSplit, .averageSplit]
        // Always in the same order, however they were chosen.
        #expect(texts(lines(scene(element, at: 20))) == ["Average split: 4,85", "Slowest split: 9,45"])
        #expect(texts(lines(scene(element, at: 2.6))) == ["Average split: 0,00", "Slowest split: 0,00"])
        #expect(element.duplicated().facts == element.facts)
        element.facts = []
        #expect(scene(element, at: 20) == nil)
    }

    @Test func theSummaryComesAfterTheLastShot() {
        var element = OverlayElement.new(.summary)
        element.animation = .none
        #expect(scene(element, at: 12.19) == nil)
        #expect(texts(lines(scene(element, at: 12.2))) == [
            "Total: 11,20", "Best split: 0,25", "Average split: 4,85", "Slowest split: 9,45", "First shot: 1,50"
        ])
        #expect(scene(element, at: 60) != nil)
        // It has a time of its own.
        element.showing = .afterShot(seconds: 1)
        #expect(scene(element, at: 60) != nil)
        // One shot has no splits to sum up.
        let one = OverlayScene(at: 60, run: makeRun(scores: [nil]), template: scored([element]), aspect: .tall).items.first
        #expect(texts(lines(one)) == ["Total: 1,50", "First shot: 1,50"])
    }

    @Test func theColumnsOfTheListCanBeChosen() {
        var element = OverlayElement(kind: .splitList, placement: .init(x: 0.5, y: 0.5, size: 0.1))
        func first(_ columns: [OverlayListColumn], score: Bool = false) -> String? {
            element.columns = columns
            element.hasScore = score
            let template = OverlayTemplate(name: "", elements: [element])
            let item = OverlayScene(at: 2.8, run: makeRun(), template: template, aspect: .tall).items.first
            return texts(lines(item)).first?.trimmingCharacters(in: .whitespaces)
        }
        #expect(element.columns == [.shot, .split])
        element.isFeed = true
        #expect(element.columns == [.shot, .time, .split])
        #expect(first([.split, .time, .shot]) == "Shot 2  1,75  +0,25")
        #expect(first([.time]) == "1,75")
        #expect(first([.split]) == "+0,25")
        #expect(first([.shot, .split]) == "Shot 2  +0,25")
        #expect(first([], score: true) == "C")
        #expect(first([]) == nil)
        #expect(element.duplicated().columns.isEmpty)
        element.isFeed = false
        #expect(first([.shot, .time]) == "1  1,50")
    }

    /// There used to be one switch for the whole overlay. What was shown then is shown now.
    @Test(arguments: [true, false])
    func theOldScoringSwitchIsKept(wasOn: Bool) throws {
        let kinds: [OverlayElement.Kind] = [.split, .splitList, .clock, .points]
        let template = OverlayTemplate(name: "", elements: kinds.map { .init(kind: $0, placement: .init(x: 0.5, y: 0.5, size: 0.1)) })
        var saved = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(template)) as? [String: Any])
        #expect(saved["showsScores"] == nil)
        saved["showsScores"] = wasOn
        let old = try JSONDecoder().decode(OverlayTemplate.self, from: JSONSerialization.data(withJSONObject: saved))
        #expect(old.elements.map(\.hasScore) == [wasOn, wasOn, false, false])
        #expect(old.elements.map(\.isHidden) == [false, false, false, !wasOn])
        // And stays so when it is saved in the new way.
        #expect(try JSONDecoder().decode(OverlayTemplate.self, from: JSONEncoder().encode(old)) == old)
    }

    @Test func aTagHasItsOwnText() {
        var element = OverlayElement.new(.tag)
        #expect(texts(lines(scene(element, at: 0))) == ["Run 1"])
        #expect(element.style.background == .lime && element.style.textColour == .black)
        element.text = "Stage 4"
        #expect(texts(lines(scene(element, at: 0))) == ["Stage 4"])
    }

    @Test func theResultsPictureHasEveryShot() {
        let run = makeRun()
        for showsScores in [true, false] {
            let template = OverlayTemplate.results(of: run, showsScores: showsScores)
            let items = OverlayScene(at: run.end, run: run, template: template, aspect: .portrait).items
            #expect(template.showsScores == showsScores && !template.showsDate)
            let list = items.first { item in template.elements.contains { $0.id == item.elementID && $0.kind == .splitList } }
            #expect(lines(list).filter { !$0.isHidden }.count == 3)
        }
    }

    @Test func anIconIsDrawnInItsColour() {
        var element = OverlayElement.new(.icon)
        #expect(scene(element, at: 0)?.content == .icon(.stopwatch))
        element.icon = .trophy
        #expect(scene(element, at: 0)?.content == .icon(.trophy))
        #expect(element.duplicated().icon == .trophy)
    }

    /// Overlays that were saved before there were separate rows and countdowns.
    @Test func olderDesignsCanStillBeRead() throws {
        let made = BuiltInTemplate.splitList.template
        #expect(made.elements.contains { $0.isFeed && $0.anchor == .trailing })
        var text = try #require(String(data: JSONEncoder().encode(made), encoding: .utf8))
        let added = [
            "newestIsFirst", "edge", "repeats", "chosenColumns", "scoreIsShown", "chosenFacts", "countdownLength", "labelIsShown"
        ].joined(separator: "|")
        let fields = try Regex(#""(\#(added))":(\[[^\]]*\]|[^,}]*),?"#)
        text = text.replacing(fields, with: "").replacing(",}", with: "}")
        let old = try JSONDecoder().decode(OverlayTemplate.self, from: Data(text.utf8))
        #expect(old.elements.allSatisfy { !$0.isFeed && $0.anchor == .center && $0.countdownSeconds == 3 })
    }

    @Test func numbersCanTellWhatTheyAre() {
        func written(_ kind: OverlayElement.Kind, label: Bool, at seconds: Double = 3) -> String? {
            var element = OverlayElement(kind: kind, placement: .init(x: 0.5, y: 0.5, size: 0.1))
            element.hasLabel = label
            return scene(element, at: seconds).map { lines($0)[0].pieces.map(\.text).joined() }
        }
        #expect(written(.firstShot, label: true) == "First shot: 1,50")
        #expect(written(.shotNumber, label: true) == "Shots: 2")
        #expect(written(.shotNumber, label: false) == "2")
        // No label without a number.
        #expect(written(.firstShot, label: true, at: 1.2) == nil)
        #expect(OverlayElement.new(.firstShot).hasLabel && OverlayElement.new(.shotNumber).hasLabel)
        #expect(!OverlayElement(kind: .firstShot, placement: .init(x: 0, y: 0, size: 0.1)).hasLabel)
    }

    @Test func lettersOnATagAreReadable() {
        for colour in [OverlayColour.lime, .white, OverlayTemplate.ScoreColours().alpha, OverlayTemplate.ScoreColours().charlie] {
            #expect(colour.contrasting == .black)
        }
        #expect(OverlayColour.black.contrasting == .white)
    }
}
