import StoreKitTest
import XCTest

/// What every walk through the app needs: a clean start, a pretend store, pictures, and answers to iPhone's questions.
class AppCase: XCTestCase {
    var app: XCUIApplication!
    var store: SKTestSession!

    override func setUpWithError() throws {
        continueAfterFailure = false
        store = try SKTestSession(configurationFileNamed: "OhThree")
        store.resetToDefaultState()
        store.clearTransactions()
        store.disableDialogs = true
        app = XCUIApplication()
        app.resetAuthorizationStatus(for: .photos)
        app.resetAuthorizationStatus(for: .microphone)
        // A fixed month, so the same cameras are out whenever this runs.
        app.launchArguments = ["-freshStart", "-today", "2027-02-10"]
        app.launchEnvironment["DEMO_PHOTO"] = ProcessInfo.processInfo.environment["DEMO_PHOTO"] ?? ""
    }

    func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "screen-\(name)"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func answerSystemQuestion(yes: Bool = true) {
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let no = home.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Don'")).firstMatch
        guard no.waitForExistence(timeout: 5) else { return }
        if !yes { no.tap(); return }
        for title in ["Allow", "OK", "Allow While Using App", "Allow Full Access"] where home.buttons[title].exists {
            home.buttons[title].tap()
            return
        }
    }

    var picker: XCUIElement { app.descendants(matching: .any)["cameraPicker"].firstMatch }
    var button: XCUIElement { app.buttons["mainButton"] }
    var pickerSays: String { picker.value as? String ?? "" }

    func text(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    func openCamera() {
        app.launch()
        app.buttons["Start shooting"].tap()
        XCTAssertTrue(button.waitForExistence(timeout: 10))
    }

    func goToSummer() {
        for _ in 0..<6 where !pickerSays.contains("Summer 01") { picker.swipeLeft(); sleep(1) }
        XCTAssertTrue(pickerSays.contains("Summer 01"), pickerSays)
    }

    func openSettings() {
        app.buttons["Options"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Settings'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.buttons["Restore purchase"].waitForExistence(timeout: 5))
        sleep(1)
    }
}
