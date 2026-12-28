import XCTest

/// From an imported video to a finished one.
@MainActor
final class OverlayAndExportTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }
    override func tearDown() async throws { XCUIDevice.shared.orientation = .portrait }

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
        let list = app.collectionViews["export-settings"], limit = app.buttons["export-video"]
        // The button lies over the end of the list, so the row has to come up above it.
        for _ in 0..<8 where !(result.exists && result.frame.maxY < limit.frame.minY - 20) {
            let from = list.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.4))
            from.press(
                forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -80)), withVelocity: .slow, thenHoldForDuration: 0.2
            )
        }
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

    func testShowsTheHitFactorAtTheEnd() {
        let app = openSample()
        app.buttons["score-shot-1"].tap()
        for score in ["alpha", "charlie", "alpha", "alpha"] { app.buttons["score-\(score)"].tap() }
        app.buttons["design-overlay"].tap()
        XCTAssertTrue(app.buttons["add-element"].waitForExistence(timeout: 10))
        // After the count, which ends 1.5 s after the last shot.
        app.sliders.firstMatch.adjust(toNormalizedSliderPosition: 1)
        app.buttons["add-element"].tap()
        app.buttons["Hit factor at the end"].tap()
        let points = app.switches["Points and time"].firstMatch
        XCTAssertTrue(points.waitForExistence(timeout: 5))
        XCTAssertEqual(points.value as? String, "1")
        attachScreenshot(named: "hit-factor")
        app.buttons["Timing"].tap()
        XCTAssertTrue(app.staticTexts["Seconds after the last shot"].waitForExistence(timeout: 5))
        attachScreenshot(named: "hit-factor-timing")
        app.buttons["All elements"].tap()

        app.buttons["add-element"].tap()
        app.buttons["Disqualified (DQ)"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["dq-reason"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(app.switches["Darken the video"].firstMatch.value as? String, "1")
        attachScreenshot(named: "disqualified")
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
