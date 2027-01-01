import XCTest

final class LiveUITests: XCTestCase {
    func testPreviewCatchesUpAfterLeavingApp() throws {
        let app = XCUIApplication()
        app.launch()
        let preview = app.descendants(matching: .any)["livePreview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        let before = try XCTUnwrap(preview.value as? String)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5)
                      || app.state == .runningBackgroundSuspended)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        let changed = expectation(for: NSPredicate(format: "value != %@", before), evaluatedWith: preview)
        wait(for: [changed], timeout: 5)
        XCTAssertTrue(app.buttons["Scan"].exists)
    }

    func testClockStartsAndUpdates() throws {
        let app = XCUIApplication()
        app.launch()
        let preview = app.descendants(matching: .any)["livePreview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        let value = try XCTUnwrap(preview.value as? String)
        XCTAssertEqual(value.split(separator: ":").count, 3)
        let changed = expectation(for: NSPredicate(format: "value != %@", value), evaluatedWith: preview)
        wait(for: [changed], timeout: 5)
        XCTAssertTrue(app.buttons["Scan"].exists)
    }
}
