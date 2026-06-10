//
//  phoneTroubleshootUITests.swift
//  phoneTroubleshootUITests
//
//  UI smoke tests that launch the app and drive each tab so the SwiftUI view layer is
//  exercised (and counted toward coverage). The Fix flow is driven deterministically via
//  the `-uiSeedFlow` launch argument so it doesn't depend on the live backend.
//

import XCTest

final class phoneTroubleshootUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launchApp(_ extraArgs: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += extraArgs
        app.launch()
        return app
    }

    /// Dismisses a Photos permission system alert if one appears.
    private func allowPhotosIfNeeded() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Allow Full Access", "Allow Access to All Photos", "Allow", "OK"] {
            let button = springboard.buttons[label]
            if button.waitForExistence(timeout: 2) { button.tap(); return }
        }
    }

    // MARK: - Tabs

    @MainActor
    func testAllTabsRender() {
        let app = launchApp()

        XCTAssertTrue(app.tabBars.buttons["Fix"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Clean Up"].exists)
        XCTAssertTrue(app.tabBars.buttons["Safety"].exists)
        XCTAssertTrue(app.tabBars.buttons["History"].exists)

        app.tabBars.buttons["Clean Up"].tap()
        XCTAssertTrue(app.staticTexts["iPhone Storage"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Safety"].tap()
        XCTAssertTrue(app.buttons["Test my speed"].waitForExistence(timeout: 5))

        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.navigationBars["Query History"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Fix"].tap()
        XCTAssertTrue(app.navigationBars["Mobile Troubleshooter"].waitForExistence(timeout: 5))
    }

    // MARK: - Clean Up

    @MainActor
    func testCleanUpStorageAndCache() {
        let app = launchApp()
        app.tabBars.buttons["Clean Up"].tap()

        XCTAssertTrue(app.staticTexts["iPhone Storage"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Clear cache"].waitForExistence(timeout: 5))
        app.buttons["Clear cache"].tap()   // exercises the clear path
        // Sections further down
        XCTAssertTrue(app.staticTexts["Free up space in Photos"].exists)
    }

    @MainActor
    func testCleanUpPhotoNavigation() {
        let app = launchApp()
        app.tabBars.buttons["Clean Up"].tap()

        let largeVideos = app.buttons["Large videos"]
        XCTAssertTrue(largeVideos.waitForExistence(timeout: 5))
        largeVideos.tap()
        allowPhotosIfNeeded()

        // Either the list, an empty state, or the title is enough to prove the screen rendered.
        XCTAssertTrue(app.navigationBars["Large videos"].waitForExistence(timeout: 8))
        app.navigationBars.buttons.element(boundBy: 0).tap()   // back

        let duplicates = app.buttons["Duplicate photos"]
        if duplicates.waitForExistence(timeout: 3) {
            duplicates.tap()
            allowPhotosIfNeeded()
            XCTAssertTrue(app.navigationBars["Duplicate photos"].waitForExistence(timeout: 8))
        }
    }

    // MARK: - Safety

    @MainActor
    func testSafetyCheckup() {
        let app = launchApp()
        app.tabBars.buttons["Safety"].tap()

        let runCheckup = app.buttons["Run checkup"]
        XCTAssertTrue(runCheckup.waitForExistence(timeout: 5))
        runCheckup.tap()
        XCTAssertTrue(app.staticTexts["Lock screen passcode"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testSafetySpeedTest() {
        let app = launchApp()
        app.tabBars.buttons["Safety"].tap()

        let testButton = app.buttons["Test my speed"]
        XCTAssertTrue(testButton.waitForExistence(timeout: 5))
        testButton.tap()
        // Network result is best-effort; just confirm the button settles back.
        XCTAssertTrue(app.buttons["Test again"].waitForExistence(timeout: 30)
                      || app.buttons["Test my speed"].waitForExistence(timeout: 5))
    }

    // MARK: - History -> Analytics

    @MainActor
    func testHistoryToAnalytics() {
        let app = launchApp()
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.navigationBars["Query History"].waitForExistence(timeout: 5))

        let analytics = app.navigationBars.buttons["Analytics"]
        if analytics.waitForExistence(timeout: 3) {
            analytics.tap()
            XCTAssertTrue(app.navigationBars["Analytics"].waitForExistence(timeout: 5))
        }
    }

    // MARK: - Evaluation harness (DEBUG)

    @MainActor
    func testEvaluationScreenOpens() {
        let app = launchApp()
        let evalButton = app.buttons["API Evaluation"]
        if evalButton.waitForExistence(timeout: 5) {
            evalButton.tap()
            XCTAssertTrue(app.navigationBars["API Evaluation"].waitForExistence(timeout: 5))
            app.buttons["Done"].tap()
        }
    }

    // MARK: - Fix flow (seeded, no network)

    @MainActor
    func testGuidedFlowToDone() {
        let app = launchApp(["-uiSeedFlow"])

        // Check question
        let yes = app.buttons["Yes, this matches"]
        XCTAssertTrue(yes.waitForExistence(timeout: 5))
        yes.tap()

        // Steps (2 steps): "Next step" then "Done with this step"
        let next = app.buttons["Next step"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        next.tap()
        let done = app.buttons["Done with this step"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()

        // Verify -> fixed
        let working = app.buttons["Yes, it's working now"]
        XCTAssertTrue(working.waitForExistence(timeout: 5))
        working.tap()

        // Done screen
        XCTAssertTrue(app.staticTexts["Problem Solved!"].waitForExistence(timeout: 5))
        app.buttons["Help with Something Else"].tap()
    }

    @MainActor
    func testGuidedFlowFallback() {
        let app = launchApp(["-uiSeedFlow"])

        let no = app.buttons["No, this doesn't match"]
        XCTAssertTrue(no.waitForExistence(timeout: 5))
        no.tap()   // only cause rejected -> fallback

        XCTAssertTrue(app.buttons["Try Describing Again"].waitForExistence(timeout: 5))
    }
}
