import XCTest

final class RelayUITests: XCTestCase {
    @MainActor
    func testDocsHandoff() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        func tap(_ name: String) {
            let button = app.buttons[name].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 8), "Missing button " + name)
            button.tap()
        }
        func record(_ name: String) {
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = name
            image.lifetime = .keepAlways
            add(image)
        }
        XCTAssertFalse(app.webViews.firstMatch.exists)
        tap("Docs That Run")
        tap("Run example")
        XCTAssertTrue(app.staticTexts["1 failing check"].waitForExistence(timeout: 4))
        record("Failing example")
        tap("Hand Off")
        tap("Rich’s Mac")
        for title in ["Meet Rich’s agent", "Add Rich’s agent", "Review task", "Send to Rich’s agent", "Accept & run", "View result", "Run fix in Docs"] {
            tap(title)
        }
        XCTAssertTrue(app.staticTexts["1 check passing"].waitForExistence(timeout: 5))
        record("Fixed example")
        tap("Approve preview")
        tap("Activity")
        XCTAssertTrue(app.staticTexts["Signatures valid"].waitForExistence(timeout: 5))
        tap("Alter a copy")
        XCTAssertTrue(app.staticTexts["Change detected"].waitForExistence(timeout: 5))
        tap("Verify original")
        XCTAssertTrue(app.staticTexts["Signatures valid"].waitForExistence(timeout: 5))
    }
}
