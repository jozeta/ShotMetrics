import XCTest

/// From an imported video to a finished one.
@MainActor
final class OverlayAndExportTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }
    override func tearDown() async throws { XCUIDevice.shared.orientation = .portrait }

    private func openSample(language: String = "en") -> XCUIApplication {
        let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let app = XCUIApplication()
        app.launchArguments = [
            "-AppleLanguages", "(\(language))", "-AppleLocale", language == "sv" ? "sv_SE" : "en_US", "--in-memory-library",
            "--sample-video", repository.appending(path: "Fixtures/Synthetic/sample.mov").path
        ]
        app.launch()
        XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 10))
        app.cells.firstMatch.tap()
        XCTAssertTrue(app.otherElements["timeline"].waitForExistence(timeout: 20))
        return app
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testDesignsAnOverlayAndExportsTheVideo() {
        let app = openSample()
        app.buttons["design-overlay"].tap()
        let canvas = app.descendants(matching: .any)["canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        attachScreenshot(named: "designer")

        XCTAssertEqual(app.switches["show-scores"].firstMatch.value as? String, "0")
        let countdown = app.switches["show-countdown"].firstMatch
        countdown.switches.firstMatch.tap()
        XCTAssertEqual(countdown.value as? String, "1")

        app.buttons["Add Icon"].tap()
        XCTAssertTrue(app.buttons["Trophy"].waitForExistence(timeout: 5))
        app.buttons["Trophy"].tap()
        XCTAssertTrue(app.buttons["Trophy"].isSelected)
        attachScreenshot(named: "designer-icon")
        app.buttons["All elements"].tap()
        app.buttons["Add Text"].tap()
        XCTAssertTrue(app.buttons["All elements"].waitForExistence(timeout: 5))
        app.buttons["All elements"].tap()

        app.buttons["Templates"].tap()
        XCTAssertTrue(app.buttons["Minimal"].waitForExistence(timeout: 5))
        attachScreenshot(named: "templates")
        app.buttons["Minimal"].tap()

        // The clock is at the top. Dragged to the middle, it jumps to the guides.
        let clock = app.buttons["Clock"]
        app.descendants(matching: .any)["element-list"].firstMatch.swipeUp()
        XCTAssertTrue(clock.waitForExistence(timeout: 5))
        clock.tap()
        XCTAssertTrue(app.buttons["Look"].waitForExistence(timeout: 5))
        let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.13))
        start.press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        app.buttons["Place"].tap()
        let fromTop = app.sliders["From the top"]
        XCTAssertTrue(fromTop.waitForExistence(timeout: 5))
        XCTAssertEqual(fromTop.normalizedSliderPosition, 0.5, accuracy: 0.03)
        attachScreenshot(named: "designer-element")
        app.navigationBars["Overlay"].buttons["Undo"].tap()
        XCTAssertEqual(fromTop.normalizedSliderPosition, 0.13, accuracy: 0.03)
        app.buttons["Done"].tap()

        app.buttons["export"].tap()
        XCTAssertTrue(app.buttons["export-video"].waitForExistence(timeout: 10))
        attachScreenshot(named: "export")
        app.buttons["export-video"].tap()
        XCTAssertTrue(app.buttons["share-video"].waitForExistence(timeout: 60))
        XCTAssertTrue(app.buttons["save-video"].isHittable)
        attachScreenshot(named: "exported")
    }

    func testTheScreensFitSideways() {
        let app = openSample()
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["design-overlay"].waitForExistence(timeout: 5))
        app.buttons["design-overlay"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Templates"].isHittable)
        attachScreenshot(named: "designer-landscape")
        app.buttons["Done"].tap()
        app.buttons["export"].tap()
        XCTAssertTrue(app.buttons["export-video"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["export-video"].isHittable)
        attachScreenshot(named: "export-landscape")
    }
}
