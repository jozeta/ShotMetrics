import Foundation
import Testing
@testable import ShotMetricsCore

struct SessionDocumentTests {
    private func sample() -> SessionDocument {
        var document = SessionDocument()
        document.audio = AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0.01)
        document.markers.setBeep(at: AudioPosition(sampleIndex: 48_000, sampleRate: 48_000))
        for (sample, score) in [(120_000, ShotScore.alpha), (144_000, .charlie)] as [(Int64, ShotScore)] {
            let shot = document.markers.addShot(at: AudioPosition(sampleIndex: sample, sampleRate: 48_000))
            document.markers.setScore(score, for: shot)
        }
        return document
    }

    @Test func survivesSavingAndLoading() throws {
        var document = sample()
        document.power = .measured(bulletWeightInGrains: 124, velocity: .metresPerSecond(320))
        document.penalties.procedurals = 1
        document.officialTime = DisplayTime(hundredths: 210)
        document.trim = 0.5...9.25
        #expect(try SessionDocument(data: document.encoded()) == document)
    }

    /// The settings were added after the first version of the format.
    @Test func readsASessionSavedWithoutDetectionSettings() throws {
        // The same as today's format, without the parts that were added.
        var file = try #require(try JSONSerialization.jsonObject(with: sample().encoded()) as? [String: Any])
        var saved = try #require(file["document"] as? [String: Any])
        var markers = try #require(saved["markers"] as? [String: Any])
        markers["suggestions"] = nil
        saved["markers"] = markers
        saved["detection"] = nil
        file["document"] = saved
        let document = try SessionDocument(data: JSONSerialization.data(withJSONObject: file))
        #expect(document.detection == nil)
        #expect(document.markers.suggestions.isEmpty)
    }

    @Test func refusesAFileFromANewerVersionOfTheApp() throws {
        var json = try #require(JSONSerialization.jsonObject(with: sample().encoded()) as? [String: Any])
        json["version"] = SessionDocument.currentVersion + 1
        let data = try JSONSerialization.data(withJSONObject: json)
        #expect(throws: SessionDocument.LoadingError.newerVersion(SessionDocument.currentVersion + 1)) {
            try SessionDocument(data: data)
        }
    }

    @Test func reportsDamagedData() {
        #expect(throws: SessionDocument.LoadingError.damaged) { try SessionDocument(data: Data("nonsense".utf8)) }
    }

    @Test func scoresWithTheLastShotAsTime() throws {
        let score = sample().score(in: .standard)
        #expect(score.totalPoints == 8)
        #expect(try abs(#require(score.hitFactor) - 4) < 1e-12)
    }

    @Test func theOfficialTimeReplacesTheLastShot() throws {
        var document = sample()
        document.officialTime = DisplayTime(hundredths: 160)
        #expect(try abs(#require(document.score(in: .standard).hitFactor) - 5) < 1e-12)
    }

    @Test func aMeasuredLoadIsRatedInTheSessionsDivision() {
        var document = sample()
        document.power = .measured(bulletWeightInGrains: 180, velocity: .feetPerSecond(950))
        #expect(document.score(in: .standard).totalPoints == 9)
        #expect(document.score(in: .production).totalPoints == 8)
        #expect(document.score(in: nil).totalPoints == 8)
    }

    @Test func shotsBeforeTheBeepAreNotScored() {
        var document = sample()
        document.markers.addShot(at: AudioPosition(sampleIndex: 10, sampleRate: 48_000))
        let score = document.score(in: .standard)
        #expect(score.isComplete)
        #expect(score.unscoredShots == 0)
    }

    @Test func withoutABeepShotsAreScoredButThereIsNoHitFactor() {
        var document = SessionDocument()
        let shot = document.markers.addShot(at: AudioPosition(sampleIndex: 10, sampleRate: 48_000))
        document.markers.setScore(.alpha, for: shot)
        #expect(document.score(in: .open).totalPoints == 5)
        #expect(document.score(in: .open).hitFactor == nil)
    }

    @Test func majorChosenByHandDoesNotApplyInAMinorOnlyDivision() {
        var document = sample()
        document.power = .level(.major)
        #expect(document.score(in: .standard).totalPoints == 9)
        #expect(document.score(in: .production).totalPoints == 8)
        #expect(document.score(in: nil).totalPoints == 9)
    }

    @Test func theCylinderDecidesIfARevolverCanScoreMajor() {
        var document = sample()
        for power in [PowerSelection.level(.major), .measured(bulletWeightInGrains: 180, velocity: .feetPerSecond(950))] {
            document.power = power
            document.cylinderCapacity = 6
            #expect(document.score(in: .revolver).totalPoints == 9)
            document.cylinderCapacity = 8
            #expect(document.score(in: .revolver).totalPoints == 8)
        }
    }
}
