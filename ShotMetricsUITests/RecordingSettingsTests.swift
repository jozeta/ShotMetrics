import XCTest

extension XCTestCase {
    /// Changes the resolution and puts it back, because the choices stay for the next test.
    @MainActor func looksAtTheRecordingSettings(_ app: XCUIApplication) {
        app.buttons["recording-settings"].tap()
        let resolution = app.buttons["capture-resolution"]
        XCTAssertTrue(resolution.waitForExistence(timeout: 5))
        XCTAssertTrue(resolution.label.contains("1080p") || resolution.value as? String == "1080p")
        XCTAssertTrue(app.buttons["capture-rate"].exists && app.buttons["capture-lens"].exists)
        XCTAssertTrue(app.switches["Grid"].exists && app.switches["phone-buttons"].exists)
        XCTAssertTrue(app.buttons["microphone"].exists && app.sliders.count == 1)
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "settings-recording"
        picture.lifetime = .keepAlways
        add(picture)
        choose("4K", in: resolution, app)
        app.navigationBars["Recording"].buttons.firstMatch.tap()
        app.buttons["recording-settings"].tap()
        XCTAssertTrue(resolution.waitForExistence(timeout: 5))
        let kept = resolution.label.contains("4K") || resolution.value as? String == "4K"
        choose("1080p", in: resolution, app)
        XCTAssertTrue(kept, "The page has to show what was chosen the last time it was open")
        app.buttons["timer-settings"].tap()
        XCTAssertTrue(app.switches["start-signal"].waitForExistence(timeout: 5))
        app.navigationBars["Timer"].buttons.firstMatch.tap()
        app.navigationBars["Recording"].buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["number-font"].waitForExistence(timeout: 5))
    }

    @MainActor private func choose(_ title: String, in picker: XCUIElement, _ app: XCUIApplication) {
        picker.tap()
        let choice = app.buttons[title].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.tap()
        XCTAssertTrue(app.navigationBars["Recording"].waitForExistence(timeout: 5))
    }
}
