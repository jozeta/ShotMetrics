import XCTest

/// The first launch, and that everything is included in the price of the app.
@MainActor
final class WelcomeTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    func testWelcomesOnceAndHoldsNothingBack() {
        let app = XCUIApplication()
        let sample = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/Synthetic/sample.mov").path
        app.launchArguments = [
            "--in-memory-library", "--welcome", "--sample-video", sample, "--sample-video", sample,
            "--sample-video", sample,
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-NSQuitAlwaysKeepsWindows", "NO"
        ]
        app.launch()
        XCTAssertTrue(app.buttons["welcome-done"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Safety first"].exists)
        keep(app, "welcome")
        app.buttons["welcome-done"].tap()

        // More than one of everything, and nothing to buy.
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 5))
        for second in [1, 2] {
            compare(app, 0, second)
            XCTAssertTrue(app.navigationBars["Comparison"].waitForExistence(timeout: 30))
            app.navigationBars["Comparison"].buttons["Close"].tap()
            XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 5))
        }
        app.buttons["settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        for _ in 0..<4 where !app.buttons["about"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["about"].isHittable)
        XCTAssertFalse(app.buttons["settings-pro"].exists)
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
