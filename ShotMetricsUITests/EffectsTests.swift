import XCTest

/// Highlights in slow motion, from the export settings to the finished video.
@MainActor
final class EffectsTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    func testExportsHighlightsInSlowMotion() {
        let app = openSample()
        app.buttons["export"].tap()

        choose("Highlights", in: "highlights", app)
        XCTAssertTrue(app.staticTexts["Shots close to each other are shown together."].waitForExistence(timeout: 5))
        keep(app, "effects-highlights")
        choose("Around the shots", in: "slow-motion", app)
        keep(app, "effects-slow")
        let shot = app.buttons["Shot 4"]
        reach(shot, app)
        XCTAssertTrue(shot.isSelected)
        shot.tap()
        XCTAssertFalse(shot.isSelected)
        keep(app, "effects-shots")

        app.buttons["export-video"].tap()
        XCTAssertTrue(app.buttons["share-video"].waitForExistence(timeout: 60))
        app.buttons["Change the settings"].tap()
        XCTAssertTrue(app.buttons["export-video"].waitForExistence(timeout: 5))
    }

    private func choose(_ choice: String, in picker: String, _ app: XCUIApplication) {
        let picker = app.buttons[picker]
        reach(picker, app)
        picker.tap()
        XCTAssertTrue(app.buttons[choice].waitForExistence(timeout: 5))
        app.buttons[choice].tap()
    }

    /// Above the export button, which covers the end of the list. A little at a time, since a flick goes past it.
    private func reach(_ element: XCUIElement, _ app: XCUIApplication) {
        let list = app.collectionViews.firstMatch, limit = app.buttons["export-video"]
        XCTAssertTrue(list.waitForExistence(timeout: 10))
        for _ in 0..<10 where !element.exists || element.frame.maxY > limit.frame.minY - 50 {
            list.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).press(
                forDuration: 0.1, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.25)),
                withVelocity: .slow, thenHoldForDuration: 0.2
            )
        }
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
