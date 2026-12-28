import AVFoundation
import ShotMetricsCore
import ShotMetricsMedia
import Testing
@testable import ShotMetrics

/// Answers without a network, and remembers what it was asked.
@MainActor
private final class FakeLookup: PlaceLookup {
    var asked: [GeoPosition] = []
    var fails = false
    /// Happens while the answer is on its way.
    var meanwhile: (() async throws -> Void)?

    func town(at position: GeoPosition) async throws -> String {
        asked.append(position)
        let event = meanwhile
        meanwhile = nil
        try await event?()
        if fails { throw URLError(.notConnectedToInternet) }
        return "Uppsala"
    }
}

@MainActor
final class PlaceFinderTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "PlaceFinderTests-\(UUID())")
    private let store: SessionStore
    private let lookup = FakeLookup()

    init() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        store = try SessionStore(
            container: SessionStore.makeContainer(inMemory: true), folders: SessionFolders(root: root.appending(path: "Sessions"))
        )
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    /// The sample, with a position as an iPhone writes it.
    private func video(filmedAt position: String?) async throws -> URL {
        let sample = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/Synthetic/sample.mov")
        let file = root.appending(path: "\(UUID()).mov")
        guard let position else {
            try FileManager.default.copyItem(at: sample, to: file)
            return file
        }
        let export = try #require(AVAssetExportSession(asset: AVURLAsset(url: sample), presetName: AVAssetExportPresetPassthrough))
        let item = AVMutableMetadataItem()
        item.identifier = .quickTimeMetadataLocationISO6709
        item.dataType = kCMMetadataDataType_QuickTimeMetadataLocation_ISO6709 as String
        item.value = position as NSString
        export.metadata = [item]
        try await export.export(to: file, as: .mov)
        return file
    }

    private func addRun(filmedAt position: String?) async throws -> Session {
        try store.addVideo(try await video(filmedAt: position), filmedAt: nil)
    }

    @Test func theTownBecomesAPartOfTheName() async throws {
        let session = try await addRun(filmedAt: "+59.8586+017.6389+012.345/"), other = try await addRun(filmedAt: nil)
        await PlaceFinder(store: store, lookup: lookup) { true }.findPlaces()
        #expect(session.record.name == "Uppsala" && other.record.name == nil)
        #expect(lookup.asked == [GeoPosition(latitude: 59.8586, longitude: 17.6389)])
        // Each is asked about once.
        await PlaceFinder(store: store, lookup: lookup) { true }.findPlaces()
        #expect(lookup.asked.count == 1)
    }

    @Test func nothingIsSentWhenTurnedOff() async throws {
        let session = try await addRun(filmedAt: "+59.8586+017.6389/")
        await PlaceFinder(store: store, lookup: lookup) { false }.findPlaces()
        #expect(lookup.asked.isEmpty && !session.placeIsSettled)
    }

    /// The welcome screen tells what is sent, so nothing may be sent before it has been read.
    @Test func nothingIsSentBeforeTheUserHasBeenTold() throws {
        let settings = try #require(UserDefaults(suiteName: "PlaceFinderTests-\(UUID())"))
        #expect(!PlaceFinder.mayAsk(settings))
        settings.set(true, forKey: WelcomeView.key)
        #expect(PlaceFinder.mayAsk(settings))
        settings.set(false, forKey: PlaceFinder.settingKey)
        #expect(!PlaceFinder.mayAsk(settings))
    }

    @Test func isTriedAgainWithoutAConnection() async throws {
        let session = try await addRun(filmedAt: "+59.8586+017.6389/")
        lookup.fails = true
        let finder = PlaceFinder(store: store, lookup: lookup) { true }
        await finder.findPlaces()
        #expect(session.place.isEmpty && !session.placeIsSettled)
        lookup.fails = false
        await finder.findPlaces()
        #expect(session.place == "Uppsala")
    }

    /// Damaged files say nothing about the connection.
    @Test func filesThatCantBeReadDontStopTheOthers() async throws {
        let session = try await addRun(filmedAt: "+59.8586+017.6389/")
        for _ in 0..<3 {
            let damaged = try await addRun(filmedAt: nil)
            try Data("not a video".utf8).write(to: try #require(store.recordedFile(id: damaged.id)))
            damaged.createdAt = .now.addingTimeInterval(60)
        }
        await PlaceFinder(store: store, lookup: lookup) { true }.findPlaces()
        #expect(session.place == "Uppsala")
    }

    @Test func aRunThatIsAddedMeanwhileGetsItsTownToo() async throws {
        _ = try await addRun(filmedAt: "+59.8586+017.6389/")
        let finder = PlaceFinder(store: store, lookup: lookup) { true }
        var added: Session?
        lookup.meanwhile = {
            added = try await self.addRun(filmedAt: "+59.8586+017.6389/")
            await finder.findPlaces()
        }
        await finder.findPlaces()
        #expect(added?.place == "Uppsala")
    }

    /// Reading a large video takes a while.
    @Test func nothingIsSentWhenTurnedOffWhileTheVideoIsRead() async throws {
        _ = try await addRun(filmedAt: "+59.8586+017.6389/")
        var questions = 0
        await PlaceFinder(store: store, lookup: lookup) {
            questions += 1
            return questions <= 2
        }.findPlaces()
        #expect(questions == 3 && lookup.asked.isEmpty)
    }

    /// The details can be open while the town is found.
    @Test func savingOtherDetailsKeepsATownThatWasFoundMeanwhile() async throws {
        let session = try await addRun(filmedAt: nil)
        let opened = SessionDetails(session)
        var details = opened
        details.title = "Best one"
        try store.settlePlace("Uppsala", of: session.id)
        try store.save(details.catchingUp(with: session, since: opened), to: session)
        #expect(session.place == "Uppsala" && session.title == "Best one")
        details.place = "The old quarry"
        try store.save(details.catchingUp(with: session, since: opened), to: session)
        #expect(session.place == "The old quarry")
    }

    @Test func whatTheUserWroteStays() async throws {
        let session = try await addRun(filmedAt: "+59.8586+017.6389/")
        var details = SessionDetails(session)
        details.place = "The old quarry"
        try store.save(details, to: session)
        await PlaceFinder(store: store, lookup: lookup) { true }.findPlaces()
        #expect(session.place == "The old quarry" && lookup.asked.isEmpty)
    }
}
