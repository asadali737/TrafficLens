//
//  TrafficLensUITests.swift
//  TrafficLensUITests
//
//  Created by Asad Ali on 01/01/2027.
//

import XCTest

final class TrafficLensUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testMainWindowShowsToolbar() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10), "Main window must appear")
        XCTAssertTrue(app.buttons["Clear"].waitForExistence(timeout: 5), "Toolbar must show the Clear button")
    }
}
