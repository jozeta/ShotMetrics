import Foundation
import Testing
@testable import ShotMetricsCore

/// Saved data that is still valid but makes no sense. It must be reported as damaged or made usable, and never end the app.
struct DamagedDataTests {
    private func read<Value: Decodable>(_ type: Value.Type, _ text: String) throws -> Value {
        try JSONDecoder().decode(type, from: Data(text.utf8))
    }

    @Test(arguments: [Int64.max, .min, 2_000_000_000_000]) func aPositionBeyondAnyRecordingIsDamaged(index: Int64) throws {
        #expect(throws: DecodingError.self) { try read(AudioPosition.self, #"{"sampleIndex":\#(index),"sampleRate":48000}"#) }
        #expect(try read(AudioPosition.self, #"{"sampleIndex":-4800,"sampleRate":48000}"#).sampleIndex == -4_800)
    }

    @Test func aTimeBeyondAnyRunIsDamaged() throws {
        #expect(throws: DecodingError.self) { try read(DisplayTime.self, #"{"hundredths":\#(Int.max)}"#) }
        #expect(throws: DecodingError.self) { try read(DisplayTime.self, #"{"hundredths":\#(Int.min)}"#) }
        // The longest that can be entered.
        let longest = try #require(DisplayTime(text: "99999.99"))
        #expect(try JSONDecoder().decode(DisplayTime.self, from: JSONEncoder().encode(longest)) == longest)
    }

    @Test func aScoreCardWithImpossibleNumbersCanBeOpened() throws {
        let card = try read(ScoreCard.self, """
        {"alpha":\(Int.max),"charlie":\(Int.min),"delta":0,"steel":\(Int.min),"misses":\(Int.max),"noShoots":0,"procedurals":0,
        "steelLeft":\(Int.min)}
        """)
        let hits = StageHits(stage: MatchStage(number: 1, paper: 4, steel: 2, noShoots: 0), card: card)
        #expect(hits[.miss] == 8 && hits.alpha == 0)
    }

    @Test func theSameShotTwiceIsKeptOnce() throws {
        var track = MarkerTrack()
        track.addShot(at: AudioPosition(sampleIndex: 10, sampleRate: 48_000))
        track.addShot(at: AudioPosition(sampleIndex: 20_000, sampleRate: 48_000))
        var file = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(track)) as? [String: Any])
        let shots = try #require(file["shots"] as? [Any])
        file["shots"] = shots + shots
        let read = try JSONDecoder().decode(MarkerTrack.self, from: JSONSerialization.data(withJSONObject: file))
        #expect(read == track)
    }

    /// Numbers that no screen lets the user choose, but that a damaged library can hold.
    @Test func extremeCommentsAndCountsAreBroughtWithinTheirLimits() throws {
        var sketch = Sketch(shape: .line, colour: .white, start: 1)
        sketch.add(Sketch.Point(x: 0.2, y: 0.2))
        #expect(try JSONDecoder().decode(Sketch.self, from: JSONEncoder().encode(sketch)) == sketch)
        var file = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(sketch)) as? [String: Any])
        for (length, expected) in [(1e30, 10.0), (-1e30, 1), (3, 3)] {
            file["length"] = length
            file["points"] = [[String: Double]](repeating: ["x": 1e300, "y": -5], count: 5_000)
            let read = try JSONDecoder().decode(Sketch.self, from: JSONSerialization.data(withJSONObject: file))
            #expect(read.length == expected && read.points.count == Sketch.mostPoints)
            #expect(read.points.allSatisfy { $0 == Sketch.Point(x: 1, y: 0) })
        }
        // A text without letters, or with too many.
        (file["shape"], file["length"]) = ("text", 3)
        for (text, expected) in [(nil, 0), (" ", 0), (String(repeating: "a", count: 5_000), Sketch.longestText)] {
            file["text"] = text
            let read = try JSONDecoder().decode(Sketch.self, from: JSONSerialization.data(withJSONObject: file))
            #expect(read.text?.count ?? 0 == expected && read.isDrawable == (expected > 0) && read.points.count == 1)
        }
        for (count, expected) in [(Int.min, 1), (Int.max, 200), (7, 7)] {
            let data = Data(#"{"sensitivity":0.5,"echoFilter":0.5,"shotCount":\#(count)}"#.utf8)
            #expect(try JSONDecoder().decode(DetectionSettings.self, from: data).shotCount == expected)
        }
    }

    @Test func aMatchWithoutStagesIsDamaged() throws {
        let data = try MatchPlan(shooters: [MatchShooter(name: "Kim")], stages: []).encoded()
        #expect(throws: SessionDocument.LoadingError.damaged) { try MatchPlan(data: data) }
    }

    @Test func aVeryLongPictureGetsAUsableSize() {
        for (wide, tall) in [(60_000.0, 1_080.0), (1_080, 60_000), (3_840, 2_160)] {
            let layout = FrameLayout(sourceWidth: wide, sourceHeight: tall, aspect: .original, fills: true, position: 0, shortSide: 2_160)
            #expect(max(layout.width, layout.height) == 3_840 && min(layout.width, layout.height) >= 2)
        }
    }
}
