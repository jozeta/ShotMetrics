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

    /// Nothing that needs a look may disappear with the list.
    func testTheHandleTellsWhatIsHidden() {
        let app = openSample()
        let handle = app.buttons["shot-list-handle"]
        app.buttons["Shot 1, 1.50 seconds, split 1.50"].tap()
        app.buttons["10 milliseconds later"].tap()
        app.buttons["Shot 3, 2.60 seconds, split 0.85"].tap()
        app.buttons["More"].tap()
        app.buttons["Set beep here"].tap()
        XCTAssertFalse(handle.label.contains("To check"))
        handle.tap()
        let tells = expectation(for: NSPredicate(format: "label CONTAINS 'To check: '"), evaluatedWith: handle)
        wait(for: [tells], timeout: 5)
        keep(app, "editor-folded-check")
        handle.tap()
        XCTAssertTrue(app.collectionViews["shot-list"].waitForExistence(timeout: 5))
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

        // A short drag is no tap, which would undo it, and one to the side is nothing.
        let grip = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        grip.press(forDuration: 0.05, thenDragTo: grip.withOffset(CGVector(dx: 0, dy: -22)))
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        let side = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        side.press(forDuration: 0.05, thenDragTo: side.withOffset(CGVector(dx: 80, dy: 0)))
        XCTAssertFalse(list.waitForNonExistence(timeout: 1.5))
        handle.tap()
        XCTAssertTrue(list.waitForNonExistence(timeout: 5))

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
