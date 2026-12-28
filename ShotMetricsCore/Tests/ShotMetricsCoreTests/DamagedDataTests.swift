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
