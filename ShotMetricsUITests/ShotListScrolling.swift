import XCTest

extension XCTestCase {
    /// Scrolls the list in the editor, which only makes the rows that are on screen.
    @MainActor func scroll(_ app: XCUIApplication, to element: XCUIElement) {
        // Clear of the buttons that float over the end of the list.
        for _ in 0..<12 where !(element.exists && element.isHittable && element.frame.maxY < app.frame.maxY - 110) {
            let list = app.collectionViews["shot-list"]
            let from = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            // Held still at the end, or the list could coast past what is looked for.
            from.press(
                forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -100)), withVelocity: .default, thenHoldForDuration: 0.3
            )
        }
        XCTAssertTrue(element.isHittable)
    }
}
