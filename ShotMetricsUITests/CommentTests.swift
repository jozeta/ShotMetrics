import XCTest

/// Speaking and drawing over a video, and a run without its video.
@MainActor
final class CommentTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }
    override func tearDown() async throws { XCUIDevice.shared.orientation = .portrait }

    private func keep(_ name: String) {
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testWritesOnTheVideo() {
        let app = openSample()
        app.buttons["comment"].tap()
        let canvas = app.descendants(matching: .any)["sketch-canvas"], rows = app.buttons.matching(identifier: "comment-row")
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        app.segmentedControls["sketch-shape"].buttons["Text"].tap()
        let place = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        place.tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("Look at the next target")
        keep("comments-writing")
        app.buttons["Save"].tap()
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(rows.firstMatch.label.contains("Look at the next target"))
        place.press(forDuration: 0.05, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
        keep("comments-text")
        // It is where it was dragged to, so a tap there changes it.
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        XCTAssertTrue(app.alerts["Change the text"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        XCTAssertEqual(rows.count, 1)
    }

    func testDrawsAndSpeaksOverTheVideo() {
        let app = openSample()
        app.buttons["comment"].tap()
        let canvas = app.descendants(matching: .any)["sketch-canvas"], rows = app.buttons.matching(identifier: "comment-row")
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        let from = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.6))
        app.segmentedControls["sketch-shape"].buttons["Arrow"].tap()
        app.buttons["Red"].tap()
        from.press(forDuration: 0.05, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.3)))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
        keep("comments-arrow")

        // The test build makes a tone instead of listening. One right after the other: the first is still being mixed in, which
        // must not end the second.
        app.buttons["speak"].tap()
        XCTAssertTrue(app.buttons["Stop"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.6)
        app.buttons["speak"].tap()
        app.buttons["speak"].tap()
        XCTAssertTrue(app.buttons["Stop"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Stop"].waitForNonExistence(timeout: 1.2))
        keep("comments-speaking")
        // It ends by itself with the video.
        XCTAssertTrue(app.buttons["Speak over the video"].waitForExistence(timeout: 10))
        let both = expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: rows)
        wait(for: [both], timeout: 5)
        keep("comments-both")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["speak"].waitForExistence(timeout: 5) && app.buttons["speak"].isHittable)
        keep("comments-landscape")
        XCUIDevice.shared.orientation = .portrait

        // The editor behind it has the same buttons.
        let page = app.navigationBars["Comments"]
        // The first one gives back the comment that the second one replaced.
        page.buttons["Undo"].tap()
        page.buttons["Undo"].tap()
        let one = expectation(for: NSPredicate(format: "count == 1"), evaluatedWith: rows)
        wait(for: [one], timeout: 5)
        page.buttons["Redo"].tap()
        page.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["export"].waitForExistence(timeout: 5))
        app.buttons["export"].tap()
        XCTAssertTrue(app.switches["Spoken comments"].waitForExistence(timeout: 10))
        keep("export-with-voice")
    }

    func testARunWithoutItsVideoKeepsItsTimes() {
        let app = openSample()
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["session-actions"].firstMatch.tap()
        app.buttons["Remove the video"].tap()
        let question = app.alerts["Remove the video?"]
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        keep("remove-video-question")
        question.buttons["Remove the video"].tap()
        let tells = expectation(for: NSPredicate(format: "label CONTAINS 'Video removed'"), evaluatedWith: app.buttons["session"])
        wait(for: [tells], timeout: 5)
        keep("library-without-video")
        app.buttons["session"].tap()
        XCTAssertTrue(app.collectionViews["shot-list"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.otherElements["timeline"].exists)
        app.buttons["score-shot-1"].tap()
        XCTAssertTrue(app.buttons["score-close"].waitForExistence(timeout: 5))
        keep("editor-without-video")
        app.buttons["result"].tap()
        XCTAssertTrue(app.images["result-picture"].waitForExistence(timeout: 15))
        keep("result-without-video")
    }
}
