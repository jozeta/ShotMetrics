import XCTest

@MainActor
final class AppShellTests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(language: String, with arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        // The in-memory library keeps the tests apart from each other and from real sessions.
        // The region decides the decimal separator.
        let region = language == "sv" ? "sv_SE" : "en_US"
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", region, "--in-memory-library"] + arguments
        app.launch()
        return app
    }

    func testStartsWithAnEmptyLibraryInBothOrientations() {
        let app = launch(language: "en")
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            XCTAssertTrue(app.staticTexts["No sessions yet"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.buttons["settings"].isHittable)
            attachScreenshot(named: "library-\(orientation.rawValue)")
        }
    }

    /// The words are English on every phone. Only the decimal sign follows the region.
    func testIsInEnglishOnASwedishPhone() {
        let app = openSample(language: "sv")
        XCTAssertTrue(app.buttons["Shot 1, 1,50 seconds, split 1,50"].waitForExistence(timeout: 10))
        attachScreenshot(named: "editor-sv")
    }

    func testShowsTheTimesOfAnImportedVideo() {
        let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let sample = repository.appending(path: "Fixtures/Synthetic/sample.mov").path
        let app = launch(language: "en", with: ["--sample-video", sample])
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 10))
        app.cells.firstMatch.tap()
        XCTAssertTrue(app.buttons["Shot 1, 1.50 seconds, split 1.50"].waitForExistence(timeout: 20))
        attachScreenshot(named: "results")
        scroll(app, to: app.buttons["Shot 4, 2.85 seconds, split 0.25"])

        // Shots share a row, so the menu has to say which one goes.
        app.buttons["Shot 2, 1.75 seconds, split 0.25"].press(forDuration: 1)
        app.buttons["Delete shot 2"].tap()
        XCTAssertTrue(app.buttons["Shot 2, 2.60 seconds, split 1.10"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Shot 1, 1.50 seconds, split 1.50"].exists)
    }

    func testMovesAMarkerAndSeesTheTimeChange() {
        let app = openSample()
        app.buttons["Shot 2, 1.75 seconds, split 0.25"].tap()
        app.buttons["10 milliseconds later"].tap()
        XCTAssertTrue(app.buttons["Shot 2, 1.76 seconds, split 0.26"].waitForExistence(timeout: 5))
        attachScreenshot(named: "editor")
        app.buttons["Undo"].tap()
        XCTAssertTrue(app.buttons["Shot 2, 1.75 seconds, split 0.25"].waitForExistence(timeout: 5))

        // The selected marker is in the middle. Dragging its flag moves it, and the other times stay.
        let timeline = app.otherElements["timeline"]
        let flag = timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 20))
        flag.press(forDuration: 0.1, thenDragTo: flag.withOffset(CGVector(dx: 25, dy: 0)))
        let old = app.buttons["Shot 2, 1.75 seconds, split 0.25"]
        XCTAssertTrue(old.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Shot 1, 1.50 seconds, split 1.50"].exists)
        app.buttons["Undo"].tap()
        XCTAssertTrue(old.waitForExistence(timeout: 5))
    }

    func testScoresARunAndOpensTheDetails() {
        let app = openSample()
        app.buttons["Shot 1, 1.50 seconds, split 1.50"].tap()
        XCTAssertFalse(app.buttons["score-alpha"].exists)
        app.buttons["score-shot-1"].tap()
        for score in ["alpha", "charlie"] { app.buttons["score-\(score)"].tap() }
        attachScreenshot(named: "scoring")
        for score in ["alpha", "alpha"] { app.buttons["score-\(score)"].tap() }
        XCTAssertFalse(app.buttons["score-alpha"].exists)
        XCTAssertEqual(app.buttons["score-shot-2"].value as? String, "C hit")
        attachScreenshot(named: "scored")
        // 5 + 3 + 5 + 5 points in 2.85 s, as Minor.
        let score = app.buttons["score-details"]
        let done = expectation(for: NSPredicate(format: "label CONTAINS '18 points' AND label CONTAINS '6.3158'"), evaluatedWith: score)
        scroll(app, to: score)
        wait(for: [done], timeout: 5)
        score.tap()
        XCTAssertTrue(app.buttons["Major"].waitForExistence(timeout: 5))
        attachScreenshot(named: "details")
        app.buttons["Major"].tap()
        app.buttons["Done"].tap()
        let major = expectation(for: NSPredicate(format: "label CONTAINS '19 points'"), evaluatedWith: score)
        wait(for: [major], timeout: 5)
    }

    func testTheListFollowsTheSelectedShot() {
        let app = openSample()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        for _ in 0..<4 { app.buttons["Next marker"].tap() }
        let last = app.buttons["Shot 4, 2.85 seconds, split 0.25"]
        XCTAssertTrue(last.waitForExistence(timeout: 5))
        XCTAssertTrue(last.isHittable)
    }

    func testScoresAShotWithoutATime() {
        let app = openSample()
        // One that was moved by hand stays, also when the beep is put after it.
        app.buttons["Shot 1, 1.50 seconds, split 1.50"].tap()
        app.buttons["10 milliseconds later"].tap()
        app.buttons["Shot 3, 2.60 seconds, split 0.85"].tap()
        app.buttons["More"].tap()
        app.buttons["Set beep here"].tap()
        let badge = app.buttons.matching(identifier: "score-shot-untimed").firstMatch
        scroll(app, to: badge)
        badge.tap()
        XCTAssertTrue(app.buttons["score-steel"].waitForExistence(timeout: 5))
        // The whole square closes it, not only the cross.
        let close = app.buttons["score-close"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        close.withOffset(CGVector(dx: 15, dy: 15)).tap()
        XCTAssertTrue(app.buttons["score-steel"].waitForNonExistence(timeout: 5))
    }

    func testATrimHandleNeitherSlipsNorLeavesTheEditor() {
        let app = openSample()
        app.buttons["trim"].tap()
        app.buttons["Drag the ends"].tap()
        let start = app.otherElements["trim-start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        let full = start.value as? String
        let grip = start.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grip.press(forDuration: 0.05, thenDragTo: grip.withOffset(CGVector(dx: 3, dy: 0)))
        XCTAssertEqual(start.value as? String, full)
        // A quick swipe from the edge of the screen is also how one goes back.
        let edge = start.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        edge.press(forDuration: 0, thenDragTo: edge.withOffset(CGVector(dx: 150, dy: 0)), withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(start.waitForExistence(timeout: 2))
        XCTAssertNotEqual(start.value as? String, full)
    }

    func testTakesTheTimesOfATimer() {
        let app = openSample()
        app.buttons["More"].tap()
        app.buttons["Times from a timer"].tap()
        let field = app.textViews["timer-times"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let apply = app.buttons["apply-timer-times"]
        XCTAssertFalse(apply.isEnabled)
        field.tap()
        field.typeText("1.52\n1.77\n1.70")
        XCTAssertTrue(app.descendants(matching: .any)["timer-problem"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(apply.isEnabled)
        attachScreenshot(named: "timer-problem")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Shot 1, 1.50 seconds, split 1.50"].waitForExistence(timeout: 5))

        app.buttons["More"].tap()
        app.buttons["Times from a timer"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("1.52\n1.77\n2.20\n2.61")
        XCTAssertTrue(app.staticTexts["What will change"].waitForExistence(timeout: 5))
        attachScreenshot(named: "timer-times")
        apply.tap()
        XCTAssertTrue(app.buttons["Shot 3, 2.20 seconds, split 0.43"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Shot 1, 1.52 seconds, split 1.52"].exists)
    }

    func testTrimsAtThePlayhead() {
        let app = openSample()
        app.buttons["Shot 2, 1.75 seconds, split 0.25"].tap()
        app.buttons["trim"].tap()
        XCTAssertTrue(app.buttons["Start the video here"].waitForExistence(timeout: 5))
        attachScreenshot(named: "trim-question")
        XCTAssertFalse(app.buttons["Show the whole video"].exists)
        app.buttons["Start the video here"].tap()
        app.buttons["Shot 4, 2.85 seconds, split 0.25"].tap()
        app.buttons["trim"].tap()
        app.buttons["End the video here"].tap()
        attachScreenshot(named: "trimmed-here")
        app.buttons["trim"].tap()
        app.buttons["Drag the ends"].tap()
        let start = app.otherElements["trim-start"], end = app.otherElements["trim-end"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertNotEqual(start.value as? String, "0.00")
        XCTAssertNotEqual(start.value as? String, end.value as? String)
        let kept = end.value as? String
        app.buttons["trim"].tap()
        app.buttons["Show the whole video"].tap()
        XCTAssertNotEqual(end.value as? String, kept)
    }

    func testTrimsWithTheHandles() {
        let app = openSample()
        app.buttons["trim"].tap()
        app.buttons["Drag the ends"].tap()
        let start = app.otherElements["trim-start"], end = app.otherElements["trim-end"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        let full = start.value as? String
        let grip = start.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grip.press(forDuration: 0.1, thenDragTo: grip.withOffset(CGVector(dx: 60, dy: 0)))
        XCTAssertNotEqual(start.value as? String, full)
        let endGrip = end.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        endGrip.press(forDuration: 0.1, thenDragTo: endGrip.withOffset(CGVector(dx: -40, dy: 0)))
        attachScreenshot(named: "trim")
        app.buttons["Whole video"].tap()
        XCTAssertEqual(start.value as? String, full)
        app.buttons["Undo"].tap()
        XCTAssertNotEqual(start.value as? String, full)
        app.buttons["trim-done"].tap()
        XCTAssertTrue(app.otherElements["timeline"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Shot 1, 1.50 seconds, split 1.50"].exists)
    }

    func testTheEditorFitsSideways() {
        let app = openSample()
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["Add shot here"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Play"].isHittable)
        XCTAssertTrue(app.buttons["Undo"].exists)
        attachScreenshot(named: "editor-landscape")
    }

    func testFilmsARunAndShowsItsTimes() {
        let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let sample = repository.appending(path: "Fixtures/Synthetic/sample.mov").path
        let app = launch(language: "en", with: ["--fake-camera", sample])
        XCTAssertTrue(app.buttons["record-run"].waitForExistence(timeout: 10))
        app.buttons["record-run"].tap()
        XCTAssertTrue(app.buttons["record"].waitForExistence(timeout: 10))
        app.buttons["Own timer"].tap()
        attachScreenshot(named: "recorder")
        app.buttons["record"].tap()
        let numbers = app.descendants(matching: .any)["live-numbers"]
        XCTAssertTrue(numbers.waitForExistence(timeout: 5))
        let counted = expectation(for: NSPredicate(format: "label CONTAINS 'Shots: 4'"), evaluatedWith: numbers)
        wait(for: [counted], timeout: 10)
        attachScreenshot(named: "recording")
        app.buttons["record"].tap()
        XCTAssertTrue(app.buttons["Shot 1, 1.50 seconds, split 1.50"].waitForExistence(timeout: 15))
        scroll(app, to: app.buttons["Shot 4, 2.85 seconds, split 0.25"])
    }

    func testFilmsWithItsOwnStartSignal() {
        let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let sample = repository.appending(path: "Fixtures/Synthetic/sample.mov").path
        let app = launch(language: "en", with: ["--fake-camera", sample])
        XCTAssertTrue(app.buttons["record-run"].waitForExistence(timeout: 10))
        app.buttons["record-run"].tap()
        XCTAssertTrue(app.buttons["signal-settings"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["signal-settings"].label.contains("Beep after 2 to 5 s"))
        attachScreenshot(named: "recorder-timer")
        app.buttons["signal-settings"].tap()
        XCTAssertTrue(app.switches["start-signal"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(app.switches["start-signal"].firstMatch.value as? String, "1")
        app.switches["par-time"].firstMatch.switches.firstMatch.tap()
        attachScreenshot(named: "signal-settings")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["signal-settings"].label.contains("par 5 s"))
        app.buttons["record"].tap()
        let numbers = app.descendants(matching: .any)["live-numbers"]
        let warned = expectation(for: NSPredicate(format: "label CONTAINS 'the phone will beep'"), evaluatedWith: numbers)
        wait(for: [warned], timeout: 3)
        attachScreenshot(named: "signal-waiting")
        let sounded = expectation(for: NSPredicate(format: "NOT (label CONTAINS 'the phone will beep')"), evaluatedWith: numbers)
        wait(for: [sounded], timeout: 10)
        app.buttons["record"].tap()
        XCTAssertTrue(app.buttons["Shot 1, 1.50 seconds, split 1.50"].waitForExistence(timeout: 15))
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

extension AppShellTests {
    /// Several shots can be added in a row, by scrolling from one to the next.
    func testAddsAnotherShotAfterScrolling() {
        let app = openSample()
        let add = app.buttons["Add shot here"], timeline = app.otherElements["timeline"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        for _ in 0..<2 {
            let grip = timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.7))
            grip.press(forDuration: 0.1, thenDragTo: grip.withOffset(CGVector(dx: -30, dy: 0)))
            XCTAssertTrue(add.waitForExistence(timeout: 5))
            add.tap()
            // The new shot can be moved right away.
            XCTAssertTrue(app.staticTexts["selected-time"].waitForExistence(timeout: 5))
            XCTAssertFalse(add.exists)
        }
        attachScreenshot(named: "added-shots")
        let last = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Shot 6,'")).firstMatch
        for _ in 0..<4 where !last.exists { app.collectionViews["shot-list"].swipeUp() }
        XCTAssertTrue(last.exists)
    }

    func testSaysHowManyShotsThereWere() {
        let app = openSample()
        let knows = app.switches["knows-shot-count"].firstMatch
        scroll(app, to: knows)
        knows.switches.firstMatch.tap()
        let fewer = app.buttons["shot-count-Decrement"], more = app.buttons["shot-count-Increment"]
        XCTAssertTrue(fewer.waitForExistence(timeout: 5))
        scroll(app, to: fewer)
        attachScreenshot(named: "shot-count")
        more.tap()
        // The made-up run has nothing else that sounds like a shot.
        XCTAssertTrue(app.descendants(matching: .any)["shot-count-problem"].waitForExistence(timeout: 5))
        attachScreenshot(named: "shot-count-too-few")
        fewer.tap()
        fewer.tap()
        attachScreenshot(named: "shot-count-three")
        XCTAssertTrue(app.buttons["Undo"].isEnabled)
        let last = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Shot 4,'")).firstMatch
        for _ in 0..<6 { app.collectionViews["shot-list"].swipeDown() }
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Shot 3,'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(last.exists)
    }

    private func looksAtTheStandardExport(_ app: XCUIApplication) {
        app.buttons["standard-export"].tap()
        XCTAssertTrue(app.buttons["resolution"].waitForExistence(timeout: 5))
        attachScreenshot(named: "settings-export")
        app.navigationBars["Export for new videos"].buttons.firstMatch.tap()
    }

    func testAboutShowsTheVersion() {
        let app = launch(language: "en")
        app.buttons["settings"].tap()
        XCTAssertTrue(app.buttons["number-font"].waitForExistence(timeout: 10))
        attachScreenshot(named: "settings")
        app.buttons["standard-overlay"].tap()
        XCTAssertTrue(app.buttons["Minimal"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Default"].isSelected)
        attachScreenshot(named: "settings-overlay")
        app.navigationBars["Overlay for new videos"].buttons.firstMatch.tap()
        looksAtTheStandardExport(app)
        looksAtTheRecordingSettings(app)
        app.buttons["number-font"].tap()
        XCTAssertTrue(app.buttons["DIN"].waitForExistence(timeout: 5))
        attachScreenshot(named: "settings-fonts")
        app.navigationBars["Times and numbers"].buttons.firstMatch.tap()
        XCTAssertTrue(app.steppers["seconds-before"].exists)
        for _ in 0..<4 where !app.buttons["about"].isHittable { app.swipeUp() }
        attachScreenshot(named: "settings-end")
        app.buttons["about"].tap()
        let version = app.staticTexts["version"]
        XCTAssertTrue(version.waitForExistence(timeout: 10))
        XCTAssertNotNil(version.label.firstMatch(of: /\d+\.\d+\.\d+/))
        // Apple requires the policy to be easy to find inside the app.
        XCTAssertTrue(app.descendants(matching: .any)["privacy-policy"].exists)
        attachScreenshot(named: "about")
    }
}
