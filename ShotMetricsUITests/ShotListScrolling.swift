import XCTest

extension XCTestCase {
    /// Scrolls the list in the editor, which only makes the rows that are on screen.
    @MainActor func scroll(_ app: XCUIApplication, to element: XCUIElement) {
        // Clear of the buttons that float over the end of the list.
        for step in 0..<24 where !(element.exists && element.isHittable && element.frame.maxY < app.frame.maxY - 110) {
            let list = app.collectionViews["shot-list"]
            // The buttons cover the lower part of it, and a finger on the knob of a slider doesn't scroll.
            let from = list.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.4))
            // Short steps, because little of the list shows on a small phone. Back again if it went past.
            // Held still at the end, or the list could coast past what is looked for.
            let end = from.withOffset(CGVector(dx: 0, dy: step < 12 ? -50 : 50))
            from.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        XCTAssertTrue(element.isHittable)
    }
}
