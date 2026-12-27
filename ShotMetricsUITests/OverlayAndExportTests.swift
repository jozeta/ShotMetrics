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

    private func chooseMinimal(in app: XCUIApplication) {
        app.buttons["Templates"].tap()
        XCTAssertTrue(app.buttons["Minimal"].waitForExistence(timeout: 5))
        attachScreenshot(named: "templates")
        app.buttons["Minimal"].tap()
    }

    private func looksAtTheResult(in app: XCUIApplication) {
        let result = app.buttons["result"]
        for _ in 0..<4 where !result.isHittable { app.collectionViews.firstMatch.swipeUp() }
        result.tap()
        XCTAssertTrue(app.images["result-picture"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["share-result"].isHittable)
        attachScreenshot(named: "result")
        app.navigationBars["Result"].buttons["Close"].tap()
    }

    func testDesignsAnOverlayAndExportsTheVideo() {
        let app = openSample()
        app.buttons["design-overlay"].tap()
        let canvas = app.descendants(matching: .any)["canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        attachScreenshot(named: "designer")

        // Scoring belongs to the elements that can show it.
        app.buttons["Split list"].tap()
        attachScreenshot(named: "designer-look")
        let scoring = app.switches["show-scores"].firstMatch
        // A little at a time, since a flick goes past it.
        let page = app.collectionViews.firstMatch
        for _ in 0..<8 where !scoring.isHittable {
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.8)).press(
                forDuration: 0.1, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.4)),
                withVelocity: .slow, thenHoldForDuration: 0.2
            )
        }
        XCTAssertEqual(scoring.value as? String, "0")
        attachScreenshot(named: "designer-list")
        app.buttons["All elements"].tap()

        app.buttons["add-element"].tap()
        app.buttons["Icon"].tap()
        XCTAssertTrue(app.buttons["Trophy"].waitForExistence(timeout: 5))
        app.buttons["Trophy"].tap()
        XCTAssertTrue(app.buttons["Trophy"].isSelected)
        attachScreenshot(named: "designer-icon")
        app.buttons["All elements"].tap()
        chooseMinimal(in: app)

        // The clock is at the top. Dragged to the middle, it jumps to the guides.
        let clock = app.buttons["Clock"]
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
        looksAtTheResult(in: app)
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
