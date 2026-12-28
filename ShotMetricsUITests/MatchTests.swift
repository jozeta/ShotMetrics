import XCTest

/// A whole match, from the names of the shooters to the winner.
@MainActor
final class MatchTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    func testAMatchFromSetupToResults() {
        let app = launch()
        setUpMatch(app)

        XCTAssertTrue(app.buttons["record-next"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Kim"].firstMatch.exists)
        keep(app, "match-next")
        shoot(app, name: "Kim")
        keep(app, "match-score-start")
        app.buttons["charlie-plus"].tap()
        app.buttons["steelLeft-plus"].tap()
        XCTAssertEqual(app.descendants(matching: .any)["alpha-hits"].label, "A, 7")
        // 7 × 5 + 3 − 10 points in 2.85 seconds.
        XCTAssertEqual(app.descendants(matching: .any)["match-total"].label, "28 points, HF 9.8246")
        keep(app, "match-score")
        app.buttons["save-score"].tap()

        // The next one is ready to shoot at once.
        XCTAssertTrue(app.buttons["record-next"].waitForExistence(timeout: 10))
        keep(app, "match-second")
        shoot(app, name: "Robin")
        app.buttons["save-score"].tap()

        // All have shot, so the results come by themselves.
        let results = app.descendants(matching: .any).matching(identifier: "match-result")
        XCTAssertTrue(results.element(boundBy: 1).waitForExistence(timeout: 10))
        XCTAssertTrue(results.element(boundBy: 0).label.hasPrefix("1, Robin"))
        XCTAssertTrue(results.element(boundBy: 1).label.contains("Kim") && results.element(boundBy: 1).label.contains("9.8246"))
        keep(app, "match-results")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["Close"].tap()

        // Both runs are in the library, under the match.
        XCTAssertTrue(app.buttons["match"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Stage 1: Kim"].exists && app.staticTexts["Stage 1: Robin"].exists)
        keep(app, "match-library")
        app.buttons["open-match"].tap()
        XCTAssertTrue(app.buttons["Show the results"].waitForExistence(timeout: 5))
    }

    func testAMatchWithTwoStages() {
        let app = launch()
        setUpMatch(app, stages: 2, shooters: ["Kim"])
        shoot(app, name: "Kim")
        app.buttons["save-score"].tap()
        XCTAssertTrue(app.buttons["Go on with stage 2"].waitForExistence(timeout: 10))
        keep(app, "match-stage-done")

        // Another try has to be confirmed, because it replaces the result.
        app.buttons["match-shooter"].tap()
        app.buttons["Shoot again"].tap()
        XCTAssertTrue(app.alerts.buttons["Cancel"].waitForExistence(timeout: 5))
        app.alerts.buttons["Cancel"].tap()

        app.buttons["Go on with stage 2"].tap()
        XCTAssertTrue(app.buttons["record-next"].waitForExistence(timeout: 5))
        shoot(app, name: "Kim")
        app.buttons["save-score"].tap()
        let result = app.descendants(matching: .any)["match-result"]
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        XCTAssertTrue(result.label.contains("90.0000 stage points") && result.label.contains("5.70 s"))
        keep(app, "match-total")
    }

    /// The next shooter must not end up on another stage than the one that was chosen.
    func testTheStageStaysAndAVideoFromTheLibraryCanBeScored() {
        let app = launch(withVideo: true)
        setUpMatch(app, stages: 2)
        let stage = app.buttons["match-stage"]
        XCTAssertTrue(stage.waitForExistence(timeout: 10))
        stage.tap()
        app.buttons["Stage 2"].tap()
        XCTAssertTrue(stage.label.contains("Stage 2") || "\(stage.value ?? "")".contains("Stage 2"), stage.debugDescription)
        app.buttons["match-results"].tap()
        XCTAssertTrue(app.navigationBars["Results"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(stage.waitForExistence(timeout: 5))
        XCTAssertTrue(stage.label.contains("Stage 2") || "\(stage.value ?? "")".contains("Stage 2"), stage.debugDescription)

        app.buttons["match-shooter"].firstMatch.tap()
        app.buttons["Choose a video from the library"].tap()
        XCTAssertTrue(app.navigationBars["Choose a video"].waitForExistence(timeout: 5))
        app.cells.firstMatch.tap()
        XCTAssertTrue(app.buttons["save-score"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["heard-time"].waitForExistence(timeout: 20))
        keep(app, "match-chosen")
        checkOfficialTime(app)
    }

    /// Entered in the editor, it must not be replaced by the empty field on the score screen.
    private func checkOfficialTime(_ app: XCUIApplication) {
        app.descendants(matching: .any)["heard-time"].firstMatch.tap()
        let details = app.buttons["score-details"]
        XCTAssertTrue(app.collectionViews["shot-list"].waitForExistence(timeout: 10))
        scroll(app, to: details)
        details.tap()
        let time = app.textFields["Official time"]
        XCTAssertTrue(app.navigationBars["Score details"].waitForExistence(timeout: 5))
        for _ in 0..<6 where !time.isHittable { app.swipeUp(velocity: .slow) }
        time.tap()
        time.typeText("5.20")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Times"].waitForExistence(timeout: 5))
        app.navigationBars["Times"].buttons.element(boundBy: 0).tap()
        let entered = app.textFields["official-time"]
        XCTAssertTrue(entered.waitForExistence(timeout: 5))
        XCTAssertEqual(entered.value as? String, "5.20")
        keep(app, "match-official-time")
    }

    private func launch(withVideo: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        let sample = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/Synthetic/sample.mov").path
        app.launchArguments = [
            "--in-memory-library", "--fake-camera", sample, "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-NSQuitAlwaysKeepsWindows", "NO"
        ]
        if withVideo { app.launchArguments += ["--sample-video", sample] }
        app.launch()
        return app
    }

    private func setUpMatch(_ app: XCUIApplication, stages: Int = 1, shooters: [String] = ["Kim", "Robin"]) {
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 10))
        app.buttons["import"].tap()
        app.buttons["New match"].tap()
        let name = app.textFields["match-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Club night")
        let shooter = app.textFields["new-shooter"]
        shooter.tap()
        // The last isn't added with return, and must not be lost.
        for name in shooters.dropLast() {
            shooter.typeText("\(name)\n")
            let added = app.textFields.matching(NSPredicate(format: "value == %@", name)).firstMatch
            XCTAssertTrue(added.waitForExistence(timeout: 5) && app.keyboards.firstMatch.waitForExistence(timeout: 5))
        }
        shooter.typeText(shooters.last ?? "")
        keep(app, "match-shooters")
        app.swipeUp()
        let steel = app.steppers["steel-targets"]
        XCTAssertTrue(steel.waitForExistence(timeout: 5))
        steel.buttons.element(boundBy: 1).tap()
        for _ in 1..<stages {
            for _ in 0..<4 where !app.buttons["add-stage"].isHittable { app.swipeUp() }
            app.buttons["add-stage"].tap()
        }
        keep(app, "match-setup")
        app.buttons["save-match"].tap()
    }

    /// Films until the four shots have been heard, and waits for the times.
    private func shoot(_ app: XCUIApplication, name: String) {
        app.buttons["record-next"].tap()
        // A tap while the match is still sliding in can be lost, and then the next one must work.
        if !app.buttons["record"].waitForExistence(timeout: 4) { app.buttons["record-next"].tap() }
        XCTAssertTrue(app.buttons["record"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts[name].firstMatch.exists)
        if name == "Kim" { keep(app, "match-recorder") }
        app.buttons["record"].tap()
        let numbers = app.descendants(matching: .any)["live-numbers"]
        wait(for: [expectation(for: NSPredicate(format: "label CONTAINS 'Shots: 4'"), evaluatedWith: numbers)], timeout: 15)
        app.buttons["record"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["heard-time"].waitForExistence(timeout: 20))
        let save = app.buttons["save-score"]
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: save)], timeout: 10)
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
