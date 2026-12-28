import Foundation
import Testing
@testable import ShotMetricsCore

struct TimerTimesTests {
    private func read(_ text: String) throws -> [Int] { try TimerTimes(text: text).times.map(\.hundredths) }

    @Test(arguments: [
        "1.50\n1.75\n2.60", "1,50\r\n1,75\r\n\r\n2,60\r\n", "1.50 1.75\t2.60", "1,50; 1,75; 2,60", "1.50, 1.75, 2.60", " 1.5 1.75 2.6 ",
        // The number of the shot, the time and the split.
        "Shot 1: 1.50 1.50\nShot 2: 1.75 0.25\nShot 3: 2.60 0.85", "1\t1.50\n2\t1.75\t+0.25\n3\t2.60\t+0.85",
        "1.50 0.00\n1.75 0.25\n2.60 0.85", "1.50 | 1.50\n1.75 | 0.25\n2.60 | 0.85",
        "Shot 1: 1.50 Split: 1.50\nShot 2: 1.75 Split: 0.25\nShot 3: 2.60 Split: 0.85",
        "Shot 1 1.50 Shot 2 1.75\nShot 3 2.60", "My stage\n1.50\n1.75\n2.60", "1.50 1.75\n2.60"
    ])
    func readsWhatTimersAndPeopleWrite(text: String) throws {
        #expect(try read(text) == [150, 175, 260])
    }

    @Test func readsMinutes() throws {
        #expect(try read("0:01.50\n1:02.50") == [150, 6_250])
        // The number of a shot is no minute.
        #expect(try read("Shot 1:1.50\nShot 2:1.75") == [150, 175])
    }

    /// From 10 seconds on, "8:10.35" could also be minutes.
    @Test(arguments: [
        "Shot 7:9.80\nShot 8:10.35\nShot 9:10.90", "7:9.80 9.80\n8:10.35 0.55\n9:10.90 0.55", "7:9.80 8:10.35 9:10.90"
    ])
    func theNumberOfAShotIsNoMinuteAfterTenSecondsEither(text: String) throws {
        #expect(try read(text) == [980, 1_035, 1_090])
    }

    @Test func numbersThatCountUpAreShots() throws {
        #expect(try read("1:10.35\n2:10.60\n3:11.00") == [1_035, 1_060, 1_100])
        #expect(try read("Shot 12:15.20") == [1_520])
        // The seconds start over, so these are minutes.
        #expect(try read("1:59.50\n2:02.50") == [11_950, 12_250])
        #expect(try read("1:10.35\n1:10.60") == [7_035, 7_060])
    }

    @Test(arguments: ["Shot 1: 1.52 1.52", "Shot 3: 1.52 0.39", "1 1.52 1.52", "1.52 1.52", "3:1.52 +0.39"])
    func aSingleShotCanHaveItsSplitToo(text: String) throws {
        #expect(try read(text) == [152])
    }

    @Test(arguments: [
        ("", TimerTimes.Problem.empty), ("\n shots \n", .empty),
        ("1.50\n1.7x5\n", .unreadable(line: 2, text: "1.7x5")),
        ("1.50\n\n2", .unreadable(line: 3, text: "2")),
        ("1.50 2 3.40", .unreadable(line: 1, text: "2")),
        ("1.503", .unreadable(line: 1, text: "1.503")), ("1.2.3", .unreadable(line: 1, text: "1.2.3")),
        ("-1.50", .unreadable(line: 1, text: "-1.50")),
        ("99999999999999999999999999.50", .unreadable(line: 1, text: "99999999999999999999…")),
        ("0.00", .outOfRange(line: 1, time: DisplayTime(hundredths: 0))),
        ("601.00", .outOfRange(line: 1, time: DisplayTime(hundredths: 60_100))),
        ("1.50\n1.75\n1.75", .notRising(line: 3, time: DisplayTime(hundredths: 175))),
        // With the number of the shot, the split has to be right as well.
        ("Run 1: 15.0 1.75 2.60 2.85", .notRising(line: 1, time: DisplayTime(hundredths: 175))),
        ("Run 1: 15.0 1.75", .notRising(line: 1, time: DisplayTime(hundredths: 175))),
        ("Shot 1: 1.50 1.50\nShot 2: 2.60 2.40", .notRising(line: 2, time: DisplayTime(hundredths: 240))),
        ("1:02.41 2.80", .notRising(line: 1, time: DisplayTime(hundredths: 280))),
        ("9223372036854775807:10.35 1:11.00", .unreadable(line: 1, text: "9223372036854775807:…")),
        // A mistake in a line with several times must not look like a time and its split.
        ("1.50 1.75 1.70 2.10\n2.40 2.60", .notRising(line: 1, time: DisplayTime(hundredths: 170))),
        ("1.50\n2.60 2.40\n2.90", .notRising(line: 2, time: DisplayTime(hundredths: 240))),
        (".95 1.20\n1.45 1.70", .unreadable(line: 1, text: ".95")),
        ("1.50 1.75 2\n2.60", .unreadable(line: 1, text: "2")),
        ("0:01:02.41", .unreadable(line: 1, text: "0:01:02.41")), ("3:1:02.41 0.39", .unreadable(line: 1, text: "3:1:02.41")),
        ("1.50 1.40", .notRising(line: 1, time: DisplayTime(hundredths: 140))),
        // Two shots, and no split to leave out.
        ("Shot 1: 1.50 Shot 2: 1.40", .notRising(line: 1, time: DisplayTime(hundredths: 140)))
    ])
    func saysWhatIsWrong(text: String, problem: TimerTimes.Problem) {
        #expect(throws: problem) { try TimerTimes(text: text) }
    }

    @Test func largeTextsAreRefused() {
        #expect(throws: TimerTimes.Problem.tooLong) { try TimerTimes(text: String(repeating: "1", count: 5_000_000)) }
        let many = (1...201).map { "\($0).00" }.joined(separator: "\n")
        #expect(throws: TimerTimes.Problem.tooMany) { try TimerTimes(text: many) }
    }
}

struct TimerMatchTests {
    private static let rate = 44_100
    private func position(_ seconds: Double, rate: Int = rate) -> AudioPosition {
        AudioPosition(sampleIndex: Int64((seconds * Double(rate)).rounded()), sampleRate: rate)
    }

    private func track(beep: Double?, _ shots: [Double], rate: Int = rate) -> MarkerTrack {
        var track = MarkerTrack(
            beep: beep.map { Marker(position: position($0, rate: rate), origin: .detected) },
            shots: shots.map { Shot(marker: Marker(position: position($0, rate: rate), origin: .detected)) }
        )
        for shot in track.shots { track.setScore(.alpha, for: shot.id) }
        return track
    }

    private func match(_ text: String, _ track: MarkerTrack, end: Double = 60) throws -> TimerMatch {
        try TimerMatch(TimerTimes(text: text), to: track, end: position(end))
    }

    private func shown(_ match: TimerMatch) -> [Int] { RunTiming(match.track)?.shots.map(\.time.hundredths) ?? [] }

    @Test func shotsKeepTheirIdentityAndGetTheTimersTimes() throws {
        let before = track(beep: 1, [2.51, 2.74, 3.62])
        let match = try match("1.50 1.75 2.60", before)
        #expect(shown(match) == [150, 175, 260])
        #expect(match.track.shots.map(\.id) == before.shots.map(\.id) && match.track.shots.allSatisfy { $0.score == .alpha })
        #expect(match.track.beep?.position == before.beep?.position && !match.movesBeep)
        #expect((match.matched, match.added, match.removed) == (3, 0, 0))
        // A new detection must not undo what the user chose.
        #expect(match.track.beep?.origin == .adjusted && match.track.shots.allSatisfy { $0.marker.origin == .adjusted })
    }

    @Test func missingShotsAreAddedAndOthersRemoved() throws {
        var before = track(beep: 1, [2.5, 3.1, 3.6, 5])
        before.suggestions = [Marker(position: position(4), confidence: 0.3, origin: .detected)]
        before.setScore(nil, for: before.shots[3].id)
        let match = try match("1.50 1.75 2.60", before)
        #expect(shown(match) == [150, 175, 260])
        #expect((match.matched, match.added, match.removed, match.removedScored) == (2, 1, 2, 1))
        #expect(match.track.shots.map(\.id)[0] == before.shots[0].id && match.track.shots.map(\.id)[2] == before.shots[2].id)
        #expect(match.ignoredSounds == 1 && match.track.suggestions.isEmpty)
        #expect(match.track.dismissedDetections.count == 3)
    }

    /// Two sounds close to one time: the closer one is the shot.
    @Test func theClosestSoundIsTheShot() throws {
        let before = track(beep: 1, [2.46, 2.505])
        #expect(try match("1.50", before).track.shots.map(\.id) == [before.shots[1].id])
    }

    @Test func aWrongBeepMovesToWhereTheTimesFit() throws {
        for beep in [0.3, nil] {
            let match = try match("1.50 1.75 2.60 2.85", track(beep: beep, [2.51, 2.75, 3.61, 3.85]))
            #expect(shown(match) == [150, 175, 260, 285])
            #expect(match.movesBeep && match.matched == 4)
            let place = try #require(match.track.beep?.position)
            #expect(place.isWithin(0.011, of: position(1)))
        }
    }

    /// The shots before a beep that was found too late are no shots until the beep has moved.
    @Test func aBeepAfterTheShotsIsMovedBack() throws {
        let sounds = [2.51, 2.75, 3.61].map { position($0) }
        let match = try TimerMatch(TimerTimes(text: "1.50 1.75 2.60"), to: track(beep: 6, []), otherSounds: sounds, end: position(60))
        #expect(shown(match) == [150, 175, 260] && match.movesBeep)
        #expect(try #require(match.track.beep?.position).isWithin(0.011, of: position(1)))
        #expect((match.matched, match.added, match.heard) == (0, 3, 3))
    }

    /// Sounds that aren't shots fit somewhere by chance.
    @Test func otherSoundsDoNotMoveABeepThatFits() throws {
        let noise = [4.0, 4.25, 5.1, 5.35, 6].map { position($0) }
        let before = track(beep: 1, [2.5, 2.75])
        let match = try TimerMatch(TimerTimes(text: "1.50 1.75 2.60 2.85"), to: before, otherSounds: noise, end: position(60))
        #expect(!match.movesBeep && match.matched == 2 && match.heard == 2)
    }

    /// Otherwise the next detection, for example after a deleted shot, would bring them back.
    @Test func soundsTheTimerDoesNotKnowStayAway() throws {
        // The last one is a little too far from its time to be seen as the same sound later.
        let sounds = [1.8, 2.5, 2.75, 3.64].map { position($0) }, uncertain = [position(5)]
        let match = try TimerMatch(
            TimerTimes(text: "1.50 1.75 2.60"), to: track(beep: 6, []), otherSounds: sounds, uncertainSounds: uncertain, end: position(60)
        )
        for sound in [sounds[0], sounds[3], uncertain[0]] { #expect(match.track.dismissedDetections.contains(sound)) }
        #expect(shown(match) == [150, 175, 260])
    }

    /// A video can have two runs, and the timer only knows one of them.
    @Test func soundsOfAnotherRunAreStillThere() throws {
        let before = track(beep: 20, [21.5, 21.75]), other = [2.5, 2.75, 3.6].map { position($0) }
        let match = try TimerMatch(TimerTimes(text: "1.50 1.75"), to: before, otherSounds: other, end: position(60))
        #expect(!match.movesBeep && match.track.dismissedDetections.isEmpty)
    }

    /// The average of the errors would move the beep so far that the first shot no longer fits.
    @Test func placingTheBeepBetterLosesNoShot() throws {
        let times = [1.0, 2, 3, 4, 5], errors = [0.045, 0, -0.04, -0.04, -0.04]
        let before = track(beep: 20, zip(times, errors).map { $0 + $1 + 2 })
        let match = try match("1.00 2.00 3.00 4.00 5.00", before)
        #expect((match.matched, match.removedScored) == (5, 0))
    }

    /// Much more than it takes, also on GitHub's slower computers. Pairing the shots exactly for every possible beep takes far longer.
    private static let quick = Duration.seconds(20)

    @Test func manySoundsAreQuickToo() throws {
        // Unevenly spaced, as in a long video from a range with others shooting.
        var sounds: [Double] = [], place = 0.0
        for index in 0..<1_000 { place += 0.2 + Double((index * 7_919) % 1_000) / 1_000; sounds.append(place) }
        let shots = sounds[400..<600].map { ((($0 - sounds[400]) + 1.5) * 100).rounded() / 100 }
        let text = shots.map { DisplayTime(hundredths: Int(($0 * 100).rounded())).text() }.joined(separator: " ")
        var matched = 0
        let time = try processorTime { matched = try match(text, track(beep: nil, sounds), end: 2_000).matched }
        #expect(matched == 200)
        #expect(time < Self.quick)
    }

    /// One shot fits any beep, so it says nothing about where the beep was.
    @Test func aSingleShotDoesNotMoveTheBeep() throws {
        let match = try match("1.50", track(beep: 1, [2.9]))
        #expect(!match.movesBeep && (match.matched, match.added, match.removed) == (0, 1, 1))
        #expect(try self.match("1.50", track(beep: nil, [2.9])).matched == 1)
    }

    @Test func aRunWithoutSoundsNeedsABeep() throws {
        #expect(shown(try match("1.50 1.75", track(beep: 1, []))) == [150, 175])
        #expect(throws: TimerMatch.Problem.noPlace) { try match("1.50 1.75", track(beep: nil, [])) }
        // A single one of several that fits is chance.
        #expect(throws: TimerMatch.Problem.noPlace) { try match("1.50 1.75 9.00", track(beep: nil, [2, 20])) }
    }

    @Test func theTimesHaveToFitInTheVideo() {
        #expect(throws: TimerMatch.Problem.videoIsTooShort) { try match("1.50 9.00", track(beep: 1, [2.5]), end: 5) }
        // The beep can't have been before the sound started.
        #expect(throws: TimerMatch.Problem.noPlace) { try match("5.00 5.25", track(beep: nil, [1, 1.25])) }
    }

    @Test(arguments: [8_000, 11_025, 22_050, 44_056, 44_100, 47_999, 48_000, 96_001])
    func everyHundredthIsShownExactly(rate: Int) throws {
        let beep = AudioPosition(sampleIndex: 12_347, sampleRate: rate)
        for start in stride(from: 1, to: 6_000, by: 199) {
            let times = (start..<(start + 199)).map { DisplayTime(hundredths: $0).text() }.joined(separator: " ")
            let match = try TimerMatch(TimerTimes(text: times), to: MarkerTrack(beep: Marker(position: beep, origin: .added)), end: nil)
            #expect(shown(match) == Array(start..<(start + 199)))
        }
    }

    @Test func damagedPositionsDoNotCrash() throws {
        let far = AudioPosition(sampleIndex: .max, sampleRate: 48_000)
        let track = MarkerTrack(beep: Marker(position: far, origin: .added), shots: [Shot(marker: Marker(position: far, origin: .added))])
        #expect(throws: TimerMatch.Problem.noPlace) { try TimerMatch(TimerTimes(text: "1.50"), to: track, end: nil) }
    }

    @Test func manyShotsAreQuick() throws {
        let seconds = (1...200).map { Double($0) * 0.25 }
        let text = seconds.map { DisplayTime(hundredths: Int($0 * 100)).text() }.joined(separator: " ")
        let track = track(beep: nil, seconds.map { $0 + 2 })
        var matched = 0
        let time = try processorTime { matched = try match(text, track).matched }
        #expect(matched == 200)
        #expect(time < Self.quick)
    }
}
