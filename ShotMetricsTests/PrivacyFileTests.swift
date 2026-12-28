import Foundation
import Testing
@testable import ShotMetrics

/// Apple asks why an app uses some system functions. The App Store refuses an app that doesn't say.
struct PrivacyFileTests {
    private struct Function: Decodable {
        let NSPrivacyAccessedAPIType: String
        let NSPrivacyAccessedAPITypeReasons: [String]
    }

    private struct File: Decodable {
        let NSPrivacyTracking: Bool
        let NSPrivacyCollectedDataTypes: [String]
        let NSPrivacyAccessedAPITypes: [Function]
    }

    private func read(_ bundle: URL) throws -> File {
        try PropertyListDecoder().decode(File.self, from: Data(contentsOf: bundle.appending(path: "PrivacyInfo.xcprivacy")))
    }

    @Test func theAppSaysWhatItUsesAndCollectsNothing() throws {
        let file = try read(Bundle.main.bundleURL)
        #expect(!file.NSPrivacyTracking && file.NSPrivacyCollectedDataTypes.isEmpty)
        let used = Set(file.NSPrivacyAccessedAPITypes.map(\.NSPrivacyAccessedAPIType))
        #expect(used == ["UserDefaults", "FileTimestamp", "DiskSpace"].reduce(into: []) { $0.insert("NSPrivacyAccessedAPICategory\($1)") })
        #expect(file.NSPrivacyAccessedAPITypes.allSatisfy { !$0.NSPrivacyAccessedAPITypeReasons.isEmpty })
    }

    @Test func theShareExtensionHasItsOwn() throws {
        let file = try read(try #require(Bundle.main.builtInPlugInsURL).appending(path: "ShotMetricsShare.appex"))
        #expect(file.NSPrivacyAccessedAPITypes.map(\.NSPrivacyAccessedAPIType) == ["NSPrivacyAccessedAPICategoryFileTimestamp"])
    }

    /// Otherwise App Store Connect asks about encryption for every build.
    @Test func theAppSaysThatItHasNoEncryptionOfItsOwn() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "ITSAppUsesNonExemptEncryption") as? Bool == false)
    }

    /// The link in the app leads to this file on GitHub.
    @Test func thePolicyThatTheAppLinksToIsInTheRepository() {
        let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        #expect(FileManager.default.fileExists(atPath: repository.appending(path: "docs/PRIVACY.md").path))
    }
}
