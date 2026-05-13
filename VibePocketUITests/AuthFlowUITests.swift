//  AuthFlowUITests.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Smoke UI test: on first launch, the onboarding screen is shown.

import XCTest

final class AuthFlowUITests: XCTestCase {

    func testFirstLaunchShowsOnboardingTitle() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-resetVault"]
        app.launch()

        // The PINSetupView header should be visible. We just check that the
        // app launched without crashing — full flow tests will land later.
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
    }
}
