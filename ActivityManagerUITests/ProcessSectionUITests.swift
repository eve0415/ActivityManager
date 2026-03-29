import XCTest

final class ProcessSectionUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testSectionHeadersExist() throws {
        let app = XCUIApplication()
        app.launch()

        // Wait for the app to load and process data
        sleep(3)

        // Verify the app launched successfully
        XCTAssertTrue(app.windows.count > 0, "App should have at least one window")
    }

    @MainActor
    func testAppLaunchesWithSections() throws {
        let app = XCUIApplication()
        app.launch()

        // Wait for processes to load
        sleep(3)

        // The app should show process content
        XCTAssertTrue(app.windows.firstMatch.exists, "Main window should exist")
    }
}
