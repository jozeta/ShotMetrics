import XCTest

/// The list of shots makes room for the video and the sound.
@MainActor
final class ShotListFoldingTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }
    override func tearDown() async throws { XCUIDevice.shared.orientation = .portrait }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testTheListFoldsAwayAndComesBack() {
        let app = openSample()
        let handle = app.buttons["shot-list-handle"], timeline = app.otherElements["timeline"], list = app.collectionViews["shot-list"]
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        XCTAssertTrue(handle.label.contains("Shots: 4") && handle.label.contains("Total: 2.85"))
        let height = timeline.frame.height
        keep(app, "editor-unfolded")

        handle.tap()
        XCTAssertTrue(list.waitForNonExistence(timeout: 5))
        XCTAssertGreaterThan(timeline.frame.height, height * 1.4)
        // Above the buttons at the bottom.
        XCTAssertLessThanOrEqual(handle.frame.maxY, app.buttons["export"].frame.minY)
        keep(app, "editor-folded")

        // Dragging works as well as tapping.
        handle.press(forDuration: 0.05, thenDragTo: timeline)
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        XCTAssertEqual(timeline.frame.height, height, accuracy: 1)
        handle.press(forDuration: 0.05, thenDragTo: app.buttons["export"])
        XCTAssertTrue(list.waitForNonExistence(timeout: 5))

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        // Not in the middle of the turn.
        XCTAssertTrue(app.buttons["Overlay"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Overlay"].waitForNonExistence(timeout: 1.5))
        keep(app, "editor-folded-sideways")
        handle.tap()
        XCTAssertTrue(list.waitForExistence(timeout: 5))
    }
}
