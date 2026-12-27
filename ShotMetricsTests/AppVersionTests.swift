import Foundation
import Testing
@testable import ShotMetrics

struct AppVersionTests {
    /// The simulator can read the repository, so the app is compared with the VERSION file itself.
    @Test func theAppShowsTheVersionInTheVersionFile() throws {
        let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let version = try String(contentsOf: repository.appending(path: "VERSION"), encoding: .utf8)
        #expect(AppVersion.current == version.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
