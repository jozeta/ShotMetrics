import XCTest

extension XCTestCase {
    /// Looks without changing anything, because the choices would stay for the next test.
    @MainActor func looksAtTheRecordingSettings(_ app: XCUIApplication) {
        app.buttons["recording-settings"].tap()
        let resolution = app.buttons["capture-resolution"]
        XCTAssertTrue(resolution.waitForExistence(timeout: 5))
        XCTAssertTrue(resolution.label.contains("1080p") || resolution.value as? String == "1080p")
        XCTAssertTrue(app.buttons["capture-rate"].exists && app.buttons["capture-lens"].exists && app.switches["Grid"].exists)
        XCTAssertTrue(app.buttons["microphone"].exists && app.sliders.count == 1)
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "settings-recording"
        picture.lifetime = .keepAlways
        add(picture)
        app.buttons["timer-settings"].tap()
        XCTAssertTrue(app.switches["start-signal"].waitForExistence(timeout: 5))
        app.navigationBars["Timer"].buttons.firstMatch.tap()
        app.navigationBars["Recording"].buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["number-font"].waitForExistence(timeout: 5))
    }
}
