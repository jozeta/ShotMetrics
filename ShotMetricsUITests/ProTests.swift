import XCTest

/// The first launch, and what the free version offers and holds back.
@MainActor
final class ProTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    func testWelcomesOnceAndOffersPro() {
        let app = XCUIApplication()
        let sample = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/Synthetic/sample.mov").path
        app.launchArguments = [
            "--in-memory-library", "--welcome", "--free-version", "--sample-video", sample, "--sample-video", sample,
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-NSQuitAlwaysKeepsWindows", "NO"
        ]
        app.launch()
        XCTAssertTrue(app.buttons["welcome-done"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Safety first"].exists)
        keep(app, "welcome")
        app.buttons["welcome-done"].tap()

        // Comparing takes Pro, and closing the offer leaves everything as it was.
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 5))
        app.buttons["import"].tap()
        app.buttons["Compare runs"].tap()
        XCTAssertTrue(app.buttons["buy-pro"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Comparing runs is a part of Pro."].exists && app.buttons["Restore a purchase"].exists)
        keep(app, "pro")
        app.buttons["Close"].tap()

        app.cells.firstMatch.tap()
        XCTAssertTrue(app.buttons["export"].waitForExistence(timeout: 20))
        app.buttons["export"].tap()
        let left = app.staticTexts["free-exports"]
        XCTAssertTrue(left.waitForExistence(timeout: 10))
        XCTAssertEqual(left.label, "Free videos with overlay left: 3")
        app.buttons["export-video"].tap()
        XCTAssertTrue(app.buttons["share-video"].waitForExistence(timeout: 60))
        app.buttons["Change the settings"].tap()
        XCTAssertTrue(left.waitForExistence(timeout: 5))
        XCTAssertEqual(left.label, "Free videos with overlay left: 2")
        keep(app, "free-export")
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
