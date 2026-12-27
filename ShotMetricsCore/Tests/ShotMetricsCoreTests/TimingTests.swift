import Foundation
import Testing
@testable import ShotMetricsCore

struct DisplayTimeTests {
    @Test(arguments: [
        (0, 0),
        (239, 0),      // 4.979 ms rounds down
        (240, 1),      // exactly half a hundredth at 48 kHz rounds up
        (480, 1),
        (48_000, 100),
        (-240, 0),     // half up also below zero
        (-241, -1)
    ] as [(Int64, Int)])
    func roundsSampleDistanceHalfUp(samples: Int64, expected: Int) {
        let start = AudioPosition(sampleIndex: 100_000, sampleRate: 48_000)
        let end = AudioPosition(sampleIndex: 100_000 + samples, sampleRate: 48_000)
        #expect(DisplayTime(from: start, to: end).hundredths == expected)
    }

    @Test func measuresAcrossDifferentSampleRates() {
        let start = AudioPosition(sampleIndex: 44_100, sampleRate: 44_100)
        let end = AudioPosition(sampleIndex: 96_000, sampleRate: 48_000)
        #expect(DisplayTime(from: start, to: end).hundredths == 100)
    }

    @Test func extremePositionsDoNotOverflow() {
        let start = AudioPosition(sampleIndex: .min, sampleRate: 1)
        let end = AudioPosition(sampleIndex: .max, sampleRate: 384_000)
        #expect(DisplayTime(from: start, to: end).hundredths == .max)
    }

    @Test(arguments: [(0, "0.00"), (5, "0.05"), (231, "2.31"), (12_345, "123.45"), (-5, "-0.05")])
    func formatsWithTwoDecimals(hundredths: Int, expected: String) {
        #expect(DisplayTime(hundredths: hundredths).text() == expected)
    }

    @Test func formatsWithDecimalComma() {
        #expect(DisplayTime(hundredths: 231).text(decimalSeparator: ",") == "2,31")
    }
}

struct AudioTimelineTests {
    @Test func includesTheAudioTracksStartOffset() {
        let timeline = AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0.25)
        #expect(timeline.assetSeconds(of: AudioPosition(sampleIndex: 48_000, sampleRate: 48_000)) == 1.25)
    }

    @Test func convertsAssetTimeBackToTheNearestSample() {
        let timeline = AudioTimeline(sampleRate: 44_100, trackStartSeconds: -0.02)
        for index in stride(from: Int64(0), to: 5_000_000, by: 77_777) {
            let position = AudioPosition(sampleIndex: index, sampleRate: 44_100)
            #expect(timeline.position(atAssetSeconds: timeline.assetSeconds(of: position)) == position)
        }
    }

    @Test func nonFiniteTimesBecomeTheTrackStart() {
        let timeline = AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0)
        #expect(timeline.position(atAssetSeconds: .nan).sampleIndex == 0)
        #expect(timeline.position(atAssetSeconds: .infinity).sampleIndex == 0)
    }

    @Test func rejectsStoredDataWithAnImpossibleSampleRate() {
        let stored = Data(#"{"sampleIndex":10,"sampleRate":0}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(AudioPosition.self, from: stored) }
        let timeline = Data(#"{"sampleRate":-1,"trackStartSeconds":0}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(AudioTimeline.self, from: timeline) }
    }
}

struct DamagedTimingDataTests {
    @Test func rejectsSampleRatesNoRecordingHas() {
        let stored = Data(#"{"sampleIndex":0,"sampleRate":9000000000000000000}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(AudioPosition.self, from: stored) }
    }

    @Test func theMostExtremeAcceptedPositionsCanBeMeasured() throws {
        let start = Data(#"{"sampleIndex":-9223372036854775808,"sampleRate":768000}"#.utf8)
        let end = Data(#"{"sampleIndex":9223372036854775807,"sampleRate":767999}"#.utf8)
        let time = try DisplayTime(
            from: JSONDecoder().decode(AudioPosition.self, from: start),
            to: JSONDecoder().decode(AudioPosition.self, from: end)
        )
        #expect(time.hundredths > 0)
    }
}
