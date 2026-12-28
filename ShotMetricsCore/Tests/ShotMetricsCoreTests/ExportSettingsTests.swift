import Foundation
import Testing
@testable import ShotMetricsCore

struct ExportNameTests {
    @Test(arguments: [
        (["El Presidente", "Kim"], "El Presidente Kim"), (["", " "], "ShotMetrics"), (["../a/b:c\\d", ""], "a b c d"),
        (["one\ntwo\u{0}"], "one two"), ([".hidden"], "hidden")
    ])
    func isSafeAsAFileName(parts: [String], name: String) {
        #expect(ExportName.make(from: parts) == name)
    }

    @Test func isNeverTooLong() {
        #expect(ExportName.make(from: [String(repeating: "å", count: 500)]).utf8.count <= 200)
    }
}

struct FrameLayoutTests {
    private func layout(_ width: Double, _ height: Double, _ aspect: ExportSettings.Aspect, fills: Bool = true,
                        position: Double = 0.5, shortSide: Int = 1_080) -> FrameLayout {
        FrameLayout(sourceWidth: width, sourceHeight: height, aspect: aspect, fills: fills, position: position, shortSide: shortSide)
    }

    @Test func keepsTheOriginalShape() {
        let same = layout(1_920, 1_080, .original)
        #expect(same.width == 1_920 && same.height == 1_080 && !same.isLimited)
        #expect(same.picture == .init(x: 0, y: 0, width: 1_920, height: 1_080))
    }

    @Test func fillingCropsAtTheChosenPlace() {
        let middle = layout(3_840, 2_160, .tall)
        #expect(middle.width == 1_080 && middle.height == 1_920)
        #expect(middle.picture.height == 1_920)
        #expect(abs(middle.picture.x + (middle.picture.width - 1_080) / 2) < 0.01)
        #expect(layout(3_840, 2_160, .tall, position: 0).picture.x == 0)
        let end = layout(3_840, 2_160, .tall, position: 1).picture
        #expect(abs(end.x + end.width - 1_080) < 0.01)
    }

    @Test func fittingShowsEverything() {
        let whole = layout(1_920, 1_080, .tall, fills: false)
        #expect(whole.width == 1_080 && whole.height == 1_920)
        #expect(whole.picture.x == 0 && whole.picture.width == 1_080)
        #expect(abs(whole.picture.y - (1_920 - whole.picture.height) / 2) < 0.01)
    }

    /// Enlarging adds nothing but size, so the user is told instead.
    @Test func neverEnlarges() {
        let cropped = layout(1_920, 1_080, .tall)
        #expect(cropped.isLimited)
        #expect(cropped.height == 1_080 && cropped.width == 608)
        #expect(cropped.picture.width <= 1_921)
        #expect(layout(1_280, 720, .original, shortSide: 2_160).width == 1_280)
    }

    @Test func sizesAreEvenAndNeverZero() {
        for aspect in ExportSettings.Aspect.allCases {
            for (width, height) in [(1_917.0, 1_079.0), (3, 5), (0, 0), (100_000, 10)] {
                let made = layout(width, height, aspect)
                #expect(made.width >= 2 && made.height >= 2 && made.width.isMultiple(of: 2) && made.height.isMultiple(of: 2))
            }
        }
    }

    @Test func presetsGiveSensibleFiles() {
        let social = ExportSettings(preset: .social), messaging = ExportSettings(preset: .messaging)
        #expect(social.aspect == .tall && social.resolution == .fullHD && social.codec == .h264)
        #expect(ExportSettings(preset: .youTube).resolution == .ultraHD)
        #expect(messaging.resolution == .fullHD)
        // Half a minute has to be small enough to send.
        let layout = layout(1_920, 1_080, .original, shortSide: messaging.resolution.shortSide)
        let bytes = messaging.estimatedBytes(seconds: 30, layout: layout, framesPerSecond: 60)
        #expect((5_000_000...25_000_000).contains(bytes))
        #expect(messaging.framesPerSecond(source: 120) == 30)
        #expect(social.framesPerSecond(source: 120) == 60)
        #expect(social.framesPerSecond(source: 25) == 25)
    }
}

struct ShotTableTests {
    /// Spreadsheets in countries with a decimal comma expect semicolons between the cells.
    @Test func followsTheDecimalSign() {
        #expect(ShotTable.csv(for: makeRun(decimalSeparator: ","), withDate: true) == """
        \u{FEFF}"Shooter";"Stage or drill";"Date";"Division";"Shot";"Time";"Split";"Score"\r
        "Kim";"El Presidente";"2026-12-27";"Production";1;1,50;1,50;"A"\r
        "Kim";"El Presidente";"2026-12-27";"Production";2;1,75;0,25;"C"\r
        "Kim";"El Presidente";"2026-12-27";"Production";3;11,20;9,45;""\r

        """)
        #expect(ShotTable.csv(for: makeRun(decimalSeparator: "."), withDate: true) == """
        \u{FEFF}"Shooter","Stage or drill","Date","Division","Shot","Time","Split","Score"\r
        "Kim","El Presidente","2026-12-27","Production",1,1.50,1.50,"A"\r
        "Kim","El Presidente","2026-12-27","Production",2,1.75,0.25,"C"\r
        "Kim","El Presidente","2026-12-27","Production",3,11.20,9.45,""\r

        """)
    }

    /// The table is shared like the video, and must not say more about the shooter.
    @Test func hasNoDateUnlessAsked() {
        let table = ShotTable.csv(for: makeRun(decimalSeparator: "."), withDate: false)
        #expect(!table.contains("2026") && !table.contains("Date"))
        #expect(table.contains("\"Kim\",\"El Presidente\",\"Production\",1,1.50,1.50,\"A\"\r\n"))
    }

    /// A spreadsheet runs a cell that starts like a formula.
    @Test(arguments: [
        ("=1+1", "\"'=1+1\""), ("+46", "\"'+46\""), ("-2", "\"'-2\""), ("@x", "\"'@x\""),
        ("a,b", "\"a,b\""), ("a\"b", "\"a\"\"b\""), ("  =1", "\"  '=1\""), ("a\nb", "\"a\nb\""), ("Kim", "\"Kim\""), ("", "\"\"")
    ])
    func escapesWhatTheUserTyped(text: String, cell: String) {
        #expect(scalars(ShotTable.cell(text)) == scalars(cell))
    }

    /// Swift counts a sign and a combining mark after it as one character, but a spreadsheet doesn't.
    @Test(arguments: [
        ("=\u{301}1", "\"'=\u{301}1\""), ("+\u{301}1", "\"'+\u{301}1\""), ("-\u{301}1", "\"'-\u{301}1\""), ("@\u{301}x", "\"'@\u{301}x\""),
        ("a\"\u{301}b", "\"a\"\"\u{301}b\""), ("a,\u{301}b", "\"a,\u{301}b\""), ("a\n\u{301}b", "\"a\n\u{301}b\""),
        ("a\r\n\u{301}b", "\"a\r\n\u{301}b\"")
    ])
    func combiningMarksHideNothing(text: String, cell: String) {
        #expect(scalars(ShotTable.cell(text)) == scalars(cell))
    }

    @Test(arguments: ["\u{200B}", "\u{FEFF}", "\t", "\r\n", "\u{0}", "\u{A0}", "\u{202E}", " \u{200B}\t"])
    func invisibleCharactersHideNoFormula(prefix: String) {
        #expect(scalars(ShotTable.cell(prefix + "=1")) == scalars("\"" + prefix + "'=1\""))
    }

    /// A spreadsheet that splits on another sign than the file uses would start a new cell in the middle of a text.
    @Test(arguments: [";", "\t", ",", "\r", "\n", "\r\n", "\u{2028}"], ["", " ", "\u{200B}", "\u{0}", " \u{FEFF}\t", "\"", "\u{301}"])
    func aDelimiterStartsNoFormula(delimiter: String, between: String) {
        // A combining mark is something to see, so what follows it doesn't start the cell.
        let isStart = between != "\u{301}"
        for sign in ["=", "+", "-", "@"] {
            let safe = "\"x" + delimiter + between.replacing("\"", with: "\"\"") + (isStart ? "'" : "") + sign + "1+1;\""
            #expect(scalars(ShotTable.cell("x" + delimiter + between + sign + "1+1;")) == scalars(safe))
        }
    }

    @Test(arguments: ["A-B", "a+b", "x = 1", "kim@home", "5, 6 - 7", "Bay 3; 25 m"])
    func ordinaryTextIsLeftAlone(text: String) {
        #expect(ShotTable.cell(text) == "\"\(text)\"")
    }

    /// Compared piece by piece, because equal strings can be written with different pieces.
    private func scalars(_ text: String) -> [Unicode.Scalar] {
        Array(text.unicodeScalars)
    }
}
