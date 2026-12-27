import Foundation
import SyntheticAudio
import Testing
@testable import ShotMetricsCore

private func at(_ milliseconds: Int64) -> AudioPosition {
    AudioPosition(sampleIndex: milliseconds * 48, sampleRate: 48_000)
}

struct MarkerTrackTests {
    @Test func keepsShotsInTimeOrder() {
        var track = MarkerTrack()
        track.addShot(at: at(3_000))
        track.addShot(at: at(1_000))
        track.addShot(at: at(2_000))
        #expect(track.shots.map(\.marker.position) == [at(1_000), at(2_000), at(3_000)])
        #expect(track.shots.allSatisfy { $0.marker.origin == .added })
    }

    @Test func movingADetectedShotMarksItAdjustedAndReorders() throws {
        var track = MarkerTrack(shots: [
            Shot(marker: Marker(position: at(1_000), confidence: 0.9, origin: .detected)),
            Shot(marker: Marker(position: at(2_000), confidence: 0.8, origin: .detected))
        ])
        let first = track.shots[0].id
        track.moveShot(first, to: at(2_500))
        #expect(track.shots.map(\.marker.position) == [at(2_000), at(2_500)])
        #expect(track.shots[1].id == first)
        #expect(track.shots[1].marker.origin == .adjusted)
    }

    @Test func movingAnAddedShotKeepsItAdded() {
        var track = MarkerTrack()
        let id = track.addShot(at: at(1_000))
        track.moveShot(id, to: at(1_100))
        #expect(track.shots[0].marker.origin == .added)
    }

    @Test func theScoreFollowsAMovedShot() {
        var track = MarkerTrack()
        let id = track.addShot(at: at(1_000))
        track.addShot(at: at(2_000))
        track.setScore(.alpha, for: id)
        track.moveShot(id, to: at(3_000))
        #expect(track.shots.map(\.score) == [nil, .alpha])
    }

    @Test func remembersDeletedDetectionsButNotDeletedAdditions() {
        var track = MarkerTrack(shots: [
            Shot(marker: Marker(position: at(1_000), confidence: 0.4, origin: .detected))
        ])
        let added = track.addShot(at: at(2_000))
        track.removeShot(track.shots[0].id)
        track.removeShot(added)
        #expect(track.shots.isEmpty)
        #expect(track.dismissedDetections == [at(1_000)])
    }

    @Test func remembersWhereADeletedAdjustedShotWasDetected() {
        var track = MarkerTrack(shots: [
            Shot(marker: Marker(position: at(1_000), confidence: 0.4, origin: .detected))
        ])
        let id = track.shots[0].id
        track.moveShot(id, to: at(1_200))
        track.moveShot(id, to: at(1_300))
        track.removeShot(id)
        #expect(track.dismissedDetections == [at(1_000)])
    }

    @Test func placesAndMovesTheBeep() {
        var track = MarkerTrack(beep: Marker(position: at(500), confidence: 0.9, origin: .detected))
        track.setBeep(at: at(600))
        #expect(track.beep?.position == at(600))
        #expect(track.beep?.origin == .adjusted)
        var empty = MarkerTrack()
        empty.setBeep(at: at(700))
        #expect(empty.beep?.origin == .added)
    }

    @Test func survivesEncodingAndRestoresOrder() throws {
        let shuffled = MarkerTrack(shots: [at(2_000), at(1_000)].map {
            Shot(marker: Marker(position: $0, confidence: nil, origin: .added), score: .steel)
        })
        #expect(shuffled.shots.first?.marker.position == at(1_000))
        let decoded = try JSONDecoder().decode(MarkerTrack.self, from: JSONEncoder().encode(shuffled))
        #expect(decoded == shuffled)
    }
}

struct RunTimingTests {
    @Test func needsABeep() {
        var track = MarkerTrack()
        track.addShot(at: at(1_000))
        #expect(RunTiming(track) == nil)
    }

    @Test func measuresFirstShotSplitsAndTotal() throws {
        var track = MarkerTrack()
        track.setBeep(at: at(1_000))
        [2_420, 2_630, 3_070].forEach { track.addShot(at: at($0)) }
        let timing = try #require(RunTiming(track))
        #expect(timing.shots.map(\.number) == [1, 2, 3])
        #expect(timing.shots.map(\.time.hundredths) == [142, 163, 207])
        #expect(timing.shots.map(\.split.hundredths) == [142, 21, 44])
        #expect(timing.firstShot?.hundredths == 142)
        #expect(timing.total?.hundredths == 207)
    }

    @Test func leavesOutShotsBeforeOrOnTheBeep() throws {
        var track = MarkerTrack()
        track.setBeep(at: at(1_000))
        let early = track.addShot(at: at(400))
        let simultaneous = track.addShot(at: at(1_000))
        track.addShot(at: at(2_000))
        let timing = try #require(RunTiming(track))
        #expect(timing.shots.map(\.number) == [1])
        #expect(timing.shotsBeforeBeep == [early, simultaneous])
    }

    @Test func splitsAlwaysAddUpToTheTotal() throws {
        var random = SeededRandom(seed: 2026)
        for _ in 0..<2_000 {
            var track = MarkerTrack()
            var sample = Int64.random(in: 0...480_000, using: &random)
            track.setBeep(at: AudioPosition(sampleIndex: sample, sampleRate: 44_100))
            for _ in 0..<Int.random(in: 1...32, using: &random) {
                sample += Int64.random(in: 1...60_000, using: &random)
                track.addShot(at: AudioPosition(sampleIndex: sample, sampleRate: 44_100))
            }
            let timing = try #require(RunTiming(track))
            #expect(timing.shots.reduce(0) { $0 + $1.split.hundredths } == timing.total?.hundredths)
        }
    }
}
