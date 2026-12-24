import StoreKitTest
import XCTest

/// Walks through the app like a person and keeps a picture of every stage.
final class WalkthroughTests: XCTestCase {
    private var app: XCUIApplication!

    private var store: SKTestSession!

    override func setUpWithError() throws {
        continueAfterFailure = false
        store = try SKTestSession(configurationFileNamed: "OhThree")
        store.resetToDefaultState()
        store.clearTransactions()
        store.disableDialogs = true
        app = XCUIApplication()
        app.launchArguments = ["-freshStart"]
        app.launchEnvironment["DEMO_PHOTO"] = ProcessInfo.processInfo.environment["DEMO_PHOTO"] ?? ""
    }

    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "screen-\(name)"
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func answerSystemQuestion() {
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for title in ["Allow", "OK", "Allow While Using App"] where home.buttons[title].waitForExistence(timeout: 2) {
            home.buttons[title].tap()
            return
        }
    }

    func testFromFirstOpenToPaidScreen() {
        app.launch()
        XCTAssertTrue(app.buttons["Start shooting"].waitForExistence(timeout: 10))
        keep("01-first-open")
        app.buttons["Start shooting"].tap()

        let button = app.buttons["mainButton"], picker = app.descendants(matching: .any)["cameraPicker"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        sleep(1)
        keep("02-camera")

        app.buttons["Options"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 3))
        sleep(1)
        keep("03-options")
        app.buttons["Done"].tap()

        // First photo, with a free camera.
        button.tap()
        XCTAssertTrue(app.buttons["Next photo"].waitForExistence(timeout: 10))
        keep("04-allow-saving")
        answerSystemQuestion()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Saved to Photos'")).firstMatch.waitForExistence(timeout: 10)
                      || app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Saved to Photos'")).firstMatch.exists)
        keep("05-photo")
        app.buttons["Next photo"].tap()

        // On to a paid camera: three free tries, then the paid screen.
        for _ in 0..<3 { picker.swipeLeft(); sleep(1) }
        XCTAssertTrue((picker.value as? String ?? "").contains("3 free tries left"), "\(picker.value ?? "")")
        keep("06-paid-camera")
        for shot in 1...3 {
            button.tap()
            XCTAssertTrue(app.buttons["Next photo"].waitForExistence(timeout: 10))
            if shot == 3 { sleep(1); keep("07-last-free-photo") }
            app.buttons["Next photo"].tap()
            sleep(1)
        }
        button.tap()
        XCTAssertTrue(app.buttons["Keep my 3 free cameras"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 10))
        sleep(2)
        keep("08-paid-screen")
        app.buttons["Keep my 3 free cameras"].tap()
        sleep(1)
        XCTAssertTrue((picker.value as? String ?? "").contains("Pocket 03"))

        app.buttons["Album"].tap()
        XCTAssertTrue(app.buttons["Use a photo you already have"].waitForExistence(timeout: 3))
        sleep(1)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'Photo'")).count, 4)
        keep("09-album")
    }

    func testClip() {
        app.launch()
        app.buttons["Start shooting"].tap()
        let button = app.buttons["mainButton"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        app.buttons["Switch to video"].tap()
        button.tap()
        answerSystemQuestion()
        XCTAssertTrue(app.buttons["Stop"].waitForExistence(timeout: 10) || button.label == "Stop")
        let moving = app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES 'Recording, ([2-9]|1[0-9]) seconds'")).firstMatch
        XCTAssertTrue(moving.waitForExistence(timeout: 12), "the counter should move")
        keep("10-recording")
        button.tap()
        XCTAssertTrue(app.buttons["Next clip"].waitForExistence(timeout: 10))
        answerSystemQuestion()
        sleep(1)
        // Video on a free camera has no limit, so nothing is counted.
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'free try'")).firstMatch.exists)
        keep("11-clip")
    }

    func testOldPhoto() {
        app.launch()
        app.buttons["Start shooting"].tap()
        XCTAssertTrue(app.buttons["Album"].waitForExistence(timeout: 5))
        app.buttons["Album"].tap()
        XCTAssertTrue(app.buttons["Use a photo you already have"].waitForExistence(timeout: 5))
        keep("14-empty-album")
        app.buttons["Use a photo you already have"].tap()
        let first = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 15))
        sleep(1)
        keep("15-photo-picker")
        // The picker belongs to iOS, so it only takes taps by position.
        first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let save = app.buttons["Save a copy"]
        XCTAssertTrue(save.waitForExistence(timeout: 15))
        let comparison = app.descendants(matching: .any)["Your photo, before and after"].firstMatch
        XCTAssertTrue(comparison.waitForExistence(timeout: 20))
        sleep(1)
        keep("16-give-it-a-look")
        save.tap()
        XCTAssertTrue(app.buttons["Next photo"].waitForExistence(timeout: 15))
        answerSystemQuestion()
        sleep(1)
        keep("17-copy-saved")
    }

    func testPaying() {
        app.launch()
        app.buttons["Start shooting"].tap()
        XCTAssertTrue(app.buttons["Options"].waitForExistence(timeout: 5))
        app.buttons["Options"].tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Settings'")).firstMatch.tap()
        app.buttons["See all ten cameras"].tap()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 10))
        sleep(1)
        keep("18-paid-from-settings")
        app.buttons["buy"].tap()
        XCTAssertTrue(app.staticTexts["All ten are yours"].waitForExistence(timeout: 15))
        sleep(1)
        keep("19-thank-you")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'All ten, for good'")).firstMatch.waitForExistence(timeout: 5))
        keep("20-settings-paid")
        store.clearTransactions()
    }

    func testCameraRefused() {
        app.launchArguments.append("-cameraRefused")
        app.launch()
        app.buttons["Start shooting"].tap()
        XCTAssertTrue(app.buttons["Open iPhone Settings"].waitForExistence(timeout: 5))
        keep("12-camera-off")
    }

    func testSettings() {
        app.launch()
        app.buttons["Start shooting"].tap()
        XCTAssertTrue(app.buttons["Options"].waitForExistence(timeout: 5))
        app.buttons["Options"].tap()
        app.swipeUp()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Settings'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Restore purchase"].waitForExistence(timeout: 5))
        sleep(1)
        keep("13-settings")
    }
}
