import XCTest

/// Apple's own check that everything has a name that can be read out, and says what it is, on the screens that are used most.
///
/// Its checks of contrast and text size mostly judge the system's own bars, so those are looked at by hand.
@MainActor
final class AccessibilityTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = true }

    private func check(_ app: XCUIApplication, _ screen: String) throws {
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait])
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "large-\(screen)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "--in-memory-library", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            // One of the largest sizes a phone can be set to.
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"
        ] + arguments
        app.launch()
        return app
    }

    func testARunWithLargeText() throws {
        let sample = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/Synthetic/sample.mov").path
        let app = launch(["--sample-video", sample])
        XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 10))
        app.cells.firstMatch.tap()
        XCTAssertTrue(app.buttons["export"].waitForExistence(timeout: 20))
        try check(app, "editor")
        app.buttons["export"].tap()
        XCTAssertTrue(app.buttons["export-video"].waitForExistence(timeout: 10))
        try check(app, "export")
        app.buttons["Close"].tap()
        app.buttons["design-overlay"].tap()
        XCTAssertTrue(app.buttons["Templates"].waitForExistence(timeout: 10))
        try check(app, "designer")
    }

    func testTheLibraryWithLargeText() throws {
        let app = launch(["--welcome", "--generated-sessions", "12"])
        XCTAssertTrue(app.buttons["welcome-done"].waitForExistence(timeout: 10))
        try check(app, "welcome")
        app.buttons["welcome-done"].tap()
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 10))
        try check(app, "library")
        app.buttons["statistics"].tap()
        XCTAssertTrue(app.navigationBars["Statistics"].waitForExistence(timeout: 5))
        try check(app, "statistics")
        app.buttons["Close"].tap()
        app.buttons["settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        try check(app, "settings")
    }
}
