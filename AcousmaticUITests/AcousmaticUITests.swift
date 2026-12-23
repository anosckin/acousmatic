import XCTest

final class AcousmaticUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLaunchShowsEmptyLibrary() {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.staticTexts["No Audiobooks Yet"].waitForExistence(timeout: 10))
    }
}
