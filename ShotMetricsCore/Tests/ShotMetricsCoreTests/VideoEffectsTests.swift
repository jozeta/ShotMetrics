import Foundation
@testable import ShotMetricsCore
import Testing

struct VideoEffectsTests {
    private let shown = 0.0...10.0
    private let moments = [2.0, 2.5, 7.0].map { VideoEffects.Moment(id: UUID(), seconds: $0) }

    private func map(_ change: (inout VideoEffects) -> Void) -> TimeMap? {
        var effects = VideoEffects()
        change(&effects)
        return effects.timeMap(for: shown, moments: moments)
    }

    @Test func nothingIsChangedByDefault() {
        #expect(map { _ in } == nil)
        #expect(map { $0.slowing = .aroundShots; $0.speed = .nan } == map { $0.slowing = .aroundShots; $0.speed = 1 })
    }

    @Test func highlightsThatMeetBecomeOne() throws {
        // 1–3.5 and 6–8.
        let map = try #require(map { $0.isHighlights = true })
        #expect(map.outputDuration == 4.5)
        #expect(map.sourceTime(atOutput: 2.4) == 3.4 && abs(map.sourceTime(atOutput: 2.6) - 6.1) < 1e-9)
        #expect(map.outputTime(atSource: 5) == nil && map.outputTime(atSource: 7) == 3.5)
    }

    @Test func aShotThatIsLeftOutIsNotShown() throws {
        let map = try #require(map { $0.isHighlights = true; $0.leftOut = [moments[2].id] })
        #expect(map.outputDuration == 2.5)
        // Without any shot, all of the video is kept.
        #expect(self.map { $0.isHighlights = true; $0.leftOut = Set(moments.map(\.id)) } == nil)
    }

    @Test func slowMotionAroundShotsShowsRealTime() throws {
        let map = try #require(map {
            $0.slowing = .aroundShots
            $0.slowBefore = 0.5
            $0.slowAfter = 0.5
        })
        // 1.5–3 and 6.5–7.5 take four times as long.
        #expect(map.outputDuration == 10 + 2.5 * 3)
        #expect(map.sourceTime(atOutput: 1.5) == 1.5 && map.sourceTime(atOutput: 3.5) == 2 && map.sourceTime(atOutput: 7.5) == 3)
    }

    @Test func highlightsCanBeSlowToo() throws {
        let map = try #require(map {
            $0.isHighlights = true
            $0.slowing = .aroundShots
            $0.slowBefore = 0
            $0.slowAfter = 0.5
            $0.speed = 0.5
        })
        #expect(map.outputDuration == 4.5 + 1.5)
    }

    @Test func aPartIsKeptInsideTheVideo() throws {
        let map = try #require(map { $0.slowing = .part; $0.part = 8...20; $0.speed = 0.5 })
        #expect(map.outputDuration == 12)
        #expect(self.map { $0.slowing = .part; $0.part = 12...20 } == nil)
        // Around the first shot until it is chosen, as all of a long video would become hours.
        #expect(try #require(self.map { $0.slowing = .part; $0.speed = 0.5 }).segments.map(\.source) == [0...1.5, 1.5...3, 3...10])
        #expect(VideoEffects().slowPart(in: 0...1, moments: []) == 0...1)
        #expect(VideoEffects().slowPart(in: 5...60, moments: []) == 5...6.5)
    }

    /// The clock never goes backwards or stands still, whatever the settings are.
    @Test(arguments: [0.5, 0.25, 0.125]) func theClockFollowsRealTimeThroughEveryChange(speed: Double) throws {
        for (isHighlights, slowing) in [(false, VideoEffects.Slowing.aroundShots), (true, .aroundShots), (true, .part)] {
            let map = try #require(map {
                $0.isHighlights = isHighlights
                $0.slowing = slowing
                $0.part = 2.2...6.8
                $0.speed = speed
            })
            let times = stride(from: 0, to: map.outputDuration, by: 1 / 60).map(map.sourceTime(atOutput:))
            #expect(zip(times, times.dropFirst()).allSatisfy { $1 > $0 })
            for (output, source) in zip(stride(from: 0, to: map.outputDuration, by: 1 / 60), times) {
                let back = try #require(map.outputTime(atSource: source))
                #expect(abs(back - output) < 1e-6)
            }
        }
    }

    @Test func settingsSavedBeforeEffectsCanBeReadAndPresetsKeepThem() throws {
        var settings = ExportSettings(preset: .messaging)
        let old = try JSONEncoder().encode(settings)
        #expect(!String(bytes: old, encoding: .utf8)!.contains("effects"))
        #expect(try JSONDecoder().decode(ExportSettings.self, from: old).effects == nil)
        settings.effects = VideoEffects()
        settings.effects?.isHighlights = true
        settings.use(.youTube)
        #expect(settings.effects?.isHighlights == true)
    }
}
