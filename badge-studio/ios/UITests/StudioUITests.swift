import XCTest

final class StudioUITests: XCTestCase {
    func testPlaybackEditAndReview() {
        let app = XCUIApplication()
        app.launch()
        let position = app.staticTexts["framePosition"]
        XCTAssertTrue(position.waitForExistence(timeout: 10))
        let first = position.label
        let changed = expectation(for: NSPredicate(format: "label != %@", first), evaluatedWith: position)
        wait(for: [changed], timeout: 5)
        app.buttons["Edit all frames"].tap()
        XCTAssertTrue(app.buttons["Enlarge drawing"].waitForExistence(timeout: 3))
        let paused = position.label
        app.buttons["Next"].tap()
        XCTAssertNotEqual(position.label, paused)
        app.buttons["Send"].tap()
        XCTAssertTrue(app.buttons["Scan"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Frames to send"].exists)
    }
}
