import Foundation
import Testing
import UIKit
@testable import ShotMetrics

@MainActor
final class LogoStoreTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "LogoStoreTests-\(UUID())")

    deinit { try? FileManager.default.removeItem(at: root) }

    private func picture(_ colour: UIColor) throws -> Data {
        let made = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 20)).image { context in
            colour.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        }
        return try #require(made.pngData())
    }

    /// The same club logo in every video is one picture.
    @Test func theSamePictureIsKeptOnce() throws {
        let logos = LogoStore(folder: root.appending(path: "Logos"))
        let first = try logos.add(picture(.red))
        #expect(try logos.add(picture(.red)) == first)
        #expect(try logos.add(picture(.blue)) != first)
    }
}
