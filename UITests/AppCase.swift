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
        // A refused card is tried again, and that can bring back the plan of the test before this one just after it was cleared.
        for _ in 1...10 {
            store.clearTransactions()
            usleep(300_000)
            if store.allTransactions().isEmpty { break }
            print("AUDIT the store still had a plan from the test before")
        }
        store.disableDialogs = true
        app = XCUIApplication()
        app.resetAuthorizationStatus(for: .photos)
        app.resetAuthorizationStatus(for: .microphone)
        app.launchArguments = ["-freshStart"]
        app.launchEnvironment["DEMO_PHOTO"] = ProcessInfo.processInfo.environment["DEMO_PHOTO"] ?? ""
        // Only tools/breaks.py uses this, to see whether the tests notice a fault.
        app.launchEnvironment["BREAK"] = ProcessInfo.processInfo.environment["BREAK"] ?? ""
    }

    override func tearDownWithError() throws {
        app?.terminate()
        store?.clearTransactions()
    }

    func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "screen-\(name)"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Presses Continue on the app's own explanation first, then answers iPhone's question.
    func answerSystemQuestion(yes: Bool = true) {
        let explanation = app.buttons["goAhead"]
        // It comes after both pictures of a pair are made, which takes a slow Mac a while.
        if explanation.waitForExistence(timeout: 15) { explanation.tap() }
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let no = home.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Don'")).firstMatch
        guard no.waitForExistence(timeout: 10) else { return }
        if !yes { no.tap(); return }
        for title in ["Allow", "OK", "Allow While Using App", "Allow Full Access"] where home.buttons[title].firstMatch.exists {
            // iOS 27 lists the same button twice.
            home.buttons[title].firstMatch.tap()
            return
        }
    }

    /// Presses the price. Some versions of iOS show Apple's own question even in the pretend store, so this answers it.
    func buy() {
        app.buttons["buy"].tap()
        guard !app.staticTexts["The full set is open"].waitForExistence(timeout: 8) else { return }
        keep("apples-question")
        for owner in [app!, XCUIApplication(bundleIdentifier: "com.apple.springboard")] {
            for title in ["Subscribe", "Confirm", "Buy", "OK"] {
                let yes = owner.buttons.matching(NSPredicate(format: "label == %@ AND identifier != 'buy'", title)).firstMatch
                if yes.exists && yes.isHittable { yes.tap(); return }
            }
        }
    }

    /// Leaves the finished picture. The price page comes up on the way once, after the first picture, so close it if it's there.
    func goOn(_ title: String = "Next photo") {
        app.buttons[title].tap()
        guard app.buttons["Not now"].waitForExistence(timeout: 3) else {
            // Seen once in many runs: the press did nothing. Noted, because a second press has to work in any case.
            if app.buttons[title].exists { print("AUDIT press on \(title) did nothing"); keep("lost-press"); app.buttons[title].tap(); sleep(1) }
            return
        }
        sleep(1)
        app.buttons["Not now"].tap()
        XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 5), "closing goes back to the picture")
        sleep(1)
        app.buttons[title].tap()
        sleep(1)
    }

    var picker: XCUIElement { app.descendants(matching: .any)["cameraPicker"].firstMatch }
    var button: XCUIElement { app.buttons["mainButton"] }
    var pickerSays: String { picker.value as? String ?? "" }

    func text(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    func openCamera() {
        app.launch()
        app.buttons["start"].tap()
        XCTAssertTrue(button.waitForExistence(timeout: 10))
    }

    /// Switches off the second picture.
    func takeSinglePictures() {
        app.buttons["oneAfter"].tap()
        XCTAssertEqual(app.buttons["oneAfter"].value as? String, "Off")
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
