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
            "--sample-video", sample,
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-NSQuitAlwaysKeepsWindows", "NO"
        ]
        app.launch()
        XCTAssertTrue(app.buttons["welcome-done"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Safety first"].exists)
        keep(app, "welcome")
        app.buttons["welcome-done"].tap()

        // One comparison is free. The second takes Pro, and closing the offer leaves everything as it was.
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 5))
        compare(app, 0, 1)
        XCTAssertTrue(app.navigationBars["Comparison"].waitForExistence(timeout: 30))
        app.navigationBars["Comparison"].buttons["Close"].tap()
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 5))
        compare(app, 0, 2)
        XCTAssertTrue(app.buttons["buy-pro"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["You can have one comparison for free. Delete it to make another."].exists)
        XCTAssertTrue(app.buttons["Restore a purchase"].exists)
        keep(app, "pro")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertEqual(app.staticTexts["free-comparisons"].label, "0 of 1 free left")
        keep(app, "comparisons-left")
        app.buttons["Cancel"].tap()

        app.cells.firstMatch.tap()
        XCTAssertTrue(app.buttons["export"].waitForExistence(timeout: 20))
        app.buttons["comment"].tap()
        XCTAssertTrue(app.staticTexts["Speaking and drawing over a video is a part of Pro."].waitForExistence(timeout: 5))
        app.buttons["Close"].tap()
        app.buttons["export"].tap()
        let left = app.staticTexts["free-overlayVideos"]
        XCTAssertTrue(left.waitForExistence(timeout: 10))
        XCTAssertEqual(left.label, "3 of 3 free left")
        app.buttons["export-video"].tap()
        XCTAssertTrue(app.buttons["share-video"].waitForExistence(timeout: 60))
        app.buttons["Change the settings"].tap()
        XCTAssertTrue(left.waitForExistence(timeout: 5))
        XCTAssertEqual(left.label, "2 of 3 free left")
        keep(app, "free-export")
    }

    private func compare(_ app: XCUIApplication, _ first: Int, _ second: Int) {
        app.buttons["import"].tap()
        app.buttons["Compare runs"].tap()
        let runs = app.buttons.matching(identifier: "choose-run")
        XCTAssertTrue(runs.firstMatch.waitForExistence(timeout: 5))
        for index in [first, second] { runs.element(boundBy: index).tap() }
        app.buttons["compare"].tap()
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
