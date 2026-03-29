//
//  ActivityManagerUITests.swift
//  ActivityManagerUITests
//
//  Created by eve0415 on 2026/03/23.
//

import XCTest

final class ActivityManagerUITests: XCTestCase {

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
}
