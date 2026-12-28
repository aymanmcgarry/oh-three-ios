import XCTest

/// The awkward moments: refusals, failures, closing halfway, pressing twice.
final class HardTests: AppCase {
    func testPhotosRefusedStillKeepsThePicture() {
        openCamera()
        button.tap()
        answerSystemQuestion(yes: false)
        XCTAssertTrue(text("Kept in this app’s album").waitForExistence(timeout: 10))
        keep("30-photos-refused")
        goOn()
        button.tap()
        XCTAssertTrue(app.buttons["Next photo"].waitForExistence(timeout: 25), "and it never asks again")
    }

    func testMicrophoneRefusedStillFilms() {
        openCamera()
        app.buttons["Switch to video"].tap()
        button.tap()
        answerSystemQuestion(yes: false)
        sleep(3)
        button.tap()
        XCTAssertTrue(app.buttons["Next clip"].waitForExistence(timeout: 25))
    }

    func testFailedPhotoCostsNoTry() {
        app.launchArguments.append("-photoFails")
        openCamera()
        goToSummer()
        button.tap()
        XCTAssertTrue(app.alerts["Something went wrong"].waitForExistence(timeout: 10))
        keep("31-photo-failed")
        app.alerts.buttons["OK"].tap()
        XCTAssertTrue(pickerSays.contains("3 free tries left"), pickerSays)
    }

    func testVideoOnAPaidCameraUsesOneTry() {
        openCamera()
        goToSummer()
        app.buttons["Switch to video"].tap()
        button.tap()
        answerSystemQuestion()
        sleep(3)
        button.tap()
        XCTAssertTrue(app.buttons["Next clip"].waitForExistence(timeout: 25))
        answerSystemQuestion()
        XCTAssertTrue(text("free try 1 of 3").waitForExistence(timeout: 10))
        keep("32-video-uses-a-try")
        goOn("Next clip")
        sleep(1)
        XCTAssertTrue(pickerSays.contains("2 free tries left"), pickerSays)
    }

    func testLeavingWhileFilmingKeepsTheClip() {
        openCamera()
        app.buttons["Switch to video"].tap()
        button.tap()
        answerSystemQuestion()
        sleep(3)
        XCUIDevice.shared.press(.home)
        sleep(3)
        app.activate()
        answerSystemQuestion()
        XCTAssertTrue(app.buttons["Next clip"].waitForExistence(timeout: 25))
        goOn("Next clip")
        XCTAssertTrue(app.buttons["Start video"].waitForExistence(timeout: 5), "ready to film again")
    }

    func testClosingAndReopeningLosesNothing() {
        openCamera()
        goToSummer()
        button.tap()
        answerSystemQuestion()
        XCTAssertTrue(app.buttons["Next photo"].waitForExistence(timeout: 25))
        goOn()
        app.buttons["Self timer"].tap()
        app.terminate()
        app.launchArguments = ["-sameAsBefore"]
        app.launch()
        XCTAssertTrue(button.waitForExistence(timeout: 10), "opens on the camera, with no welcome")
        XCTAssertFalse(app.buttons["start"].exists)
        XCTAssertTrue(pickerSays.contains("Summer 01"), "the last camera is remembered: \(pickerSays)")
        XCTAssertTrue(pickerSays.contains("2 free tries left"), pickerSays)
        XCTAssertEqual(app.buttons["Self timer"].value as? String, "3 seconds")
        app.buttons["Album"].tap()
        XCTAssertTrue(app.buttons["Photo"].waitForExistence(timeout: 5))
    }

    /// Every choice on every screen is changed, the app is closed, and every one is still there.
    func testEveryChoiceSurvivesAReopening() {
        func flip(_ name: String) {
            let row = app.switches[name].firstMatch
            for _ in 0..<4 where !row.isHittable { app.swipeUp() }
            row.switches.firstMatch.exists ? row.switches.firstMatch.tap() : row.tap()
        }
        func check(_ name: String, _ value: String) {
            let row = app.switches[name].firstMatch
            for _ in 0..<4 where !row.exists { app.swipeUp() }
            XCTAssertEqual(row.value as? String, value, name)
        }
        openCamera()
        goToSummer()
        app.buttons["Flash"].tap()
        app.buttons["Self timer"].tap(); app.buttons["Self timer"].tap()
        takeSinglePictures()
        app.buttons["date"].tap()
        XCTAssertTrue(app.sliders["year"].waitForExistence(timeout: 5))
        app.sliders["year"].adjust(toNormalizedSliderPosition: 1)
        app.buttons["Options"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
        for name in ["The one after", "Date stamp"] { check(name, name == "Date stamp" ? "1" : "0") }
        flip("Date stamp")
        flip("plainCopy")
        app.buttons["Done"].tap()
        openSettings()
        flip("Camera sounds")
        sleep(1)

        app.terminate()
        app.launchArguments = ["-sameAsBefore"]
        app.launch()
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        XCTAssertTrue(pickerSays.contains("Summer 01"), pickerSays)
        XCTAssertEqual(app.buttons["Flash"].value as? String, "On")
        XCTAssertEqual(app.buttons["Self timer"].value as? String, "10 seconds")
        XCTAssertEqual(app.buttons["oneAfter"].value as? String, "Off")
        XCTAssertFalse(app.buttons["date"].exists, "the date stays switched off")
        app.buttons["Options"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '2009' OR value CONTAINS '2009'")).firstMatch.exists, "the year")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '10 seconds' OR value CONTAINS '10 seconds'")).firstMatch.exists, "the timer")
        check("The one after", "0")
        check("Date stamp", "0")
        check("plainCopy", "1")
        keep("76-choices-kept")
        app.buttons["Done"].tap()
        openSettings()
        check("Camera sounds", "0")
    }

    /// Old photos take from the same three tries as new ones, and the fourth asks for the plan.
    func testCopiesOfOldPhotosUseTries() {
        openCamera()
        goToSummer()
        for shot in 1...4 {
            app.buttons["Album"].tap()
            let old = app.buttons["Use a photo you already have"]
            XCTAssertTrue(old.waitForExistence(timeout: 5))
            sleep(1)
            old.tap()
            let first = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo'")).firstMatch
            XCTAssertTrue(first.waitForExistence(timeout: 60))
            sleep(1)
            first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            let save = app.buttons["Save a copy"]
            XCTAssertTrue(save.waitForExistence(timeout: 30))
            XCTAssertTrue(app.descendants(matching: .any)["comparison"].firstMatch.waitForExistence(timeout: 30))
            save.tap()
            if shot == 4 { break }
            XCTAssertTrue(app.buttons["Next photo"].waitForExistence(timeout: 25))
            if shot == 1 { answerSystemQuestion() }
            XCTAssertTrue(text("free try \(shot) of 3").waitForExistence(timeout: 10), "copy \(shot)")
            goOn()
            sleep(1)
            XCTAssertTrue(pickerSays.contains(["2 free tries left", "1 free try left", "No free tries left"][shot - 1]), pickerSays)
        }
        XCTAssertTrue(app.buttons["Keep my 3 free cameras"].waitForExistence(timeout: 10))
        XCTAssertTrue(text("You’ve used your 3 free tries with Summer 01").exists)
        keep("77-copies-used-up")
    }

    /// The month runs out while the app stays open on the camera. Nothing tells the app, and the next picture counts as a free try again.
    func testThePlanRunsOutWhileTheAppStaysOpen() throws {
        if #unavailable(iOS 26) { throw XCTSkip("the pretend store answers only inside the app on this version of iOS") }
        store.timeRate = .oneRenewalEveryThirtySeconds
        buyAMonth()
        try store.disableAutoRenewForTransaction(identifier: XCTUnwrap(store.allTransactions().last).identifier)
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        goToSummer()
        sleep(75)
        button.tap()
        answerSystemQuestion()
        XCTAssertTrue(app.buttons["Next photo"].waitForExistence(timeout: 25))
        XCTAssertTrue(text("free try 1 of 3").waitForExistence(timeout: 10))
        keep("78-plan-ran-out")
    }

    /// Settings names the day the plan renews, and the day it ends once it was cancelled.
    func testSettingsNamesTheRightDay() throws {
        if #unavailable(iOS 26) { throw XCTSkip("the pretend store answers only inside the app on this version of iOS") }
        buyAMonth()
        let words = DateFormatter()
        words.locale = Locale(identifier: "en_US")
        words.dateStyle = .medium
        // A day of room, because the store counts in its own time zone.
        let days = (-1...1).map { words.string(from: Calendar.current.date(byAdding: .day, value: $0, to: Calendar.current.date(byAdding: .month, value: 1, to: .now)!)!) }
        XCTAssertTrue(days.contains { text("Every camera. Renews \($0)").exists }, "one of \(days): \(text("Every camera").label)")
        keep("79-renews")
        try store.disableAutoRenewForTransaction(identifier: XCTUnwrap(store.allTransactions().last).identifier)
        XCTAssertTrue(text("It won’t renew").waitForExistence(timeout: 20))
        XCTAssertTrue(days.contains { text("Every camera until \($0). It won’t renew").exists }, "one of \(days): \(text("Every camera").label)")
        keep("80-ends")
    }

    /// The date on the camera is today's, at both ends of the world. At any moment one of them has another day than the test Mac, which may run on Greenwich time.
    func testTheDateIsTodayWhereverYouAre() {
        for place in ["Pacific/Kiritimati", "Pacific/Pago_Pago"] {
            app.launchArguments = ["-freshStart"]
            app.launchEnvironment["TZ"] = place
            openCamera()
            let words = DateFormatter()
            words.locale = Locale(identifier: "en_US_POSIX")
            words.timeZone = TimeZone(identifier: place)
            words.dateFormat = "MM dd"
            let today = "'03 \(words.string(from: .now))"
            XCTAssertEqual(app.buttons["date"].label, "Date stamp \(today)", place)
            app.buttons["Options"].tap()
            let example = app.descendants(matching: .any)["Stamp example"].firstMatch
            XCTAssertTrue(example.waitForExistence(timeout: 5))
            XCTAssertEqual(example.value as? String, today, place)
            app.terminate()
        }
    }

    func testPressingTwiceTakesOnePair() {
        openCamera()
        button.doubleTap()
        answerSystemQuestion()
        XCTAssertTrue(app.buttons["Next photo"].waitForExistence(timeout: 25))
        goOn()
        sleep(1)
        XCTAssertFalse(app.buttons["Next photo"].exists)
        app.buttons["Album"].tap()
        XCTAssertTrue(app.buttons["Photo"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'Photo'")).count, 2, "one press, one pair")
    }

    func testTimerCountsDownAndCanBeCancelled() {
        openCamera()
        app.buttons["Self timer"].tap()
        button.tap()
        XCTAssertTrue(app.buttons["Cancel timer"].waitForExistence(timeout: 3) || button.label == "Cancel timer")
        button.tap()
        sleep(4)
        XCTAssertFalse(app.buttons["Next photo"].exists, "a cancelled timer takes nothing")
        button.tap()
        answerSystemQuestion()
        XCTAssertTrue(app.buttons["Next photo"].waitForExistence(timeout: 25))
    }

    /// After buying, the person is back on the camera they wanted and nothing sells to them again.
    func testBuyingBringsYouBack() {
        openCamera()
        goToSummer()
        for shot in 1...3 {
            button.tap()
            if shot == 1 { answerSystemQuestion() }
            XCTAssertTrue(app.buttons["Next photo"].waitForExistence(timeout: 25))
            goOn()
            sleep(1)
        }
        button.tap()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["buy"].label.contains("4.99 a month"))
        for words in ["You’ve used your 3 free tries with Summer 01.", "All 11 cameras, for photos and video.", "Newest: Handheld 98", "Renews every month until you cancel."] {
            XCTAssertTrue(text(words).exists, words)
        }
        for name in ["Restore", "Terms", "Privacy", "Keep my 3 free cameras"] {
            XCTAssertTrue(app.descendants(matching: .any)[name].firstMatch.exists, name)
        }
        app.buttons["buy"].doubleTap()
        XCTAssertTrue(app.buttons["Back to Summer 01"].waitForExistence(timeout: 15))
        XCTAssertEqual(store.allTransactions().count, 1, "pressing twice pays once")
        app.buttons["Back to Summer 01"].tap()
        sleep(1)
        XCTAssertTrue(pickerSays.contains("In your plan"), pickerSays)
        button.tap()
        XCTAssertTrue(app.buttons["Next photo"].waitForExistence(timeout: 25))
        XCTAssertFalse(text("free try").exists)
        goOn()
        openSettings()
        XCTAssertFalse(app.buttons["See all cameras"].exists)
    }

    /// When the plan ends, the paid cameras lock, the free ones work, and every picture is still there.
    func testPlanEndingTakesNothingAway() throws {
        openCamera()
        openSettings()
        app.buttons["See all cameras"].tap()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 10))
        app.buttons["buy"].tap()
        XCTAssertTrue(app.staticTexts["The full set is open"].waitForExistence(timeout: 15))
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(text("Manage or cancel plan").waitForExistence(timeout: 5))
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        goToSummer()
        for shot in 1...4 {
            button.tap()
            if shot == 1 { answerSystemQuestion() }
            XCTAssertTrue(app.buttons["Next photo"].waitForExistence(timeout: 25))
            app.buttons["Next photo"].tap()
            sleep(1)
        }
        try store.expireSubscription(productIdentifier: "ohthree.all.monthly")
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        for _ in 0..<20 where !pickerSays.contains("3 free tries left") { sleep(1) }
        XCTAssertTrue(pickerSays.contains("3 free tries left"), pickerSays)
        app.buttons["Album"].tap()
        XCTAssertTrue(app.buttons["Photo"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'Photo'")).count, 8)
    }

    /// A new person has a finished photo within two minutes, questions from the iPhone included.
    func testFirstPictureTakesUnderTwoMinutes() {
        app.launch()
        let began = Date.now
        app.buttons["start"].tap()
        XCTAssertTrue(button.waitForExistence(timeout: 20))
        button.tap()
        answerSystemQuestion()
        XCTAssertTrue(text("Saved to Photos").waitForExistence(timeout: 60))
        let seconds = Date.now.timeIntervalSince(began)
        print("AUDIT first picture | \(Int(seconds)) seconds from the first tap")
        XCTAssertLessThan(seconds, 120)
    }

    /// A phone call, or a phone that fills up, ends the video and keeps it.
    func testCallAndFullPhoneKeepTheVideo() {
        for shortcut in ["-callComesIn", "-phoneFills", "-cameraStopsFilming"] {
            app.launchArguments = ["-freshStart", shortcut]
            openCamera()
            app.buttons["Switch to video"].tap()
            button.tap()
            answerSystemQuestion()
            XCTAssertTrue(app.buttons["Next clip"].waitForExistence(timeout: 40), "\(shortcut) ends the video by itself")
            answerSystemQuestion()
            goOn("Next clip")
            if shortcut == "-cameraStopsFilming" {
                let words = app.buttons["The camera stopped. Tap to start it again."]
                XCTAssertTrue(words.waitForExistence(timeout: 5), "it says so after the video is safe")
                keep("72-camera-stopped")
                words.tap()
                XCTAssertTrue(words.waitForNonExistence(timeout: 5), "one tap starts it again")
            }
            app.buttons["Album"].tap()
            XCTAssertTrue(app.buttons["Video"].waitForExistence(timeout: 5), "\(shortcut) keeps the video")
            app.terminate()
        }
    }

    /// The way on after a clip that ended by itself, and was looked at for a while. The first press has to work.
    func testNextWorksAfterLookingAtAClip() {
        executionTimeAllowance = 1200
        // The first round answers iPhone's questions, so the others have none. The full check does two rounds, the hunt for rare faults six.
        let isHunt = ProcessInfo.processInfo.environment["MANY_ROUNDS"] != nil
        for round in 1...(isHunt ? 6 : 2) {
            app.launchArguments = ["-freshStart", "-phoneFills"]
            openCamera()
            app.buttons["Switch to video"].tap()
            button.tap()
            // Later rounds have no question left. Looking for one anyway keeps asking the app what is on screen, like the test that failed.
            answerSystemQuestion()
            XCTAssertTrue(app.buttons["Next clip"].waitForExistence(timeout: 40))
            answerSystemQuestion()
            app.buttons["Next clip"].tap()
            // The price page, or the camera when Apple had no price yet.
            if app.buttons["Not now"].waitForExistence(timeout: 5) || !app.buttons["Next clip"].exists { app.terminate(); continue }
            keep("lost-press")
            app.buttons["Next clip"].tap()
            sleep(3)
            keep("lost-press-2")
            app.buttons["trash"].firstMatch.tap()
            sleep(3)
            keep("lost-press-then-trash")
            print("AUDIT press on Next clip lost")
            if !isHunt { return XCTFail("Next clip did nothing, round \(round)") }
            app.terminate()
        }
    }

    /// Everything in the album can be shared at once and deleted at once, without paying.
    func testShareAndDeleteEverything() {
        openCamera()
        for shot in 1...2 {
            button.tap()
            if shot == 1 { answerSystemQuestion() }
            XCTAssertTrue(app.buttons["Next photo"].waitForExistence(timeout: 25))
            goOn()
        }
        app.buttons["Album"].tap()
        XCTAssertTrue(app.buttons["More"].waitForExistence(timeout: 5))
        app.buttons["More"].tap()
        XCTAssertTrue(app.buttons["Share all"].waitForExistence(timeout: 5))
        sleep(1)
        keep("62-album-menu")
        app.buttons["Share all"].tap()
        sleep(3)
        keep("63-share-all")
        let close = app.buttons["Close"].firstMatch
        if close.exists, close.isHittable { close.tap() } else { app.swipeDown(velocity: .fast) }
        sleep(2)
        app.buttons["More"].tap()
        XCTAssertTrue(app.buttons["Delete all"].waitForExistence(timeout: 5))
        app.buttons["Delete all"].tap()
        sleep(1)
        keep("64-delete-all")
        XCTAssertTrue(app.alerts.buttons["Cancel"].firstMatch.exists, "there is a way back")
        app.alerts.buttons["Delete all"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Nothing here yet"].waitForExistence(timeout: 5))
    }

    /// The price page comes up by itself once: after the first picture, never again, not even after a restart.
    func testPricePageComesUpOnce() {
        openCamera()
        sleep(3) // time for the price to load
        func shoot() {
            button.tap()
            XCTAssertTrue(app.buttons["Next photo"].waitForExistence(timeout: 25))
        }
        shoot()
        answerSystemQuestion()
        XCTAssertTrue(text("Saved to Photos").waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["buy"].exists, "the person looks at the picture first")
        app.buttons["Next photo"].tap()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 5))
        XCTAssertTrue(text("Your first shot is saved").exists)
        XCTAssertTrue(app.buttons["Not now"].isHittable, "the way out is there at once")
        sleep(1)
        keep("61-price-page-once")
        app.buttons["Not now"].tap()
        XCTAssertTrue(app.buttons["buy"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Next photo"].exists, "back on the picture")
        app.buttons["Next photo"].tap()
        XCTAssertTrue(app.buttons["Next photo"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(pickerSays.contains("Pocket 03"))
        shoot()
        sleep(2)
        app.buttons["Next photo"].tap()
        XCTAssertFalse(app.buttons["buy"].waitForExistence(timeout: 3), "never a second time")
        app.terminate()
        app.launchArguments = ["-sameAsBefore"]
        app.launch()
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        sleep(3)
        shoot()
        sleep(2)
        app.buttons["Next photo"].tap()
        XCTAssertFalse(app.buttons["buy"].waitForExistence(timeout: 3), "not after a restart either")
    }

    /// Someone who already opened the prices in Settings isn't shown them again.
    func testPricePageStaysAwayOnceSeen() {
        openCamera()
        openSettings()
        app.buttons["See all cameras"].tap()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 10))
        app.buttons["Not now"].tap()
        sleep(1)
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        button.tap()
        answerSystemQuestion()
        XCTAssertTrue(text("Saved to Photos").waitForExistence(timeout: 25))
        app.buttons["Next photo"].tap()
        XCTAssertFalse(app.buttons["buy"].waitForExistence(timeout: 3))
    }

    /// The newest camera is one swipe to the left of the first one, with its own 3 tries.
    func testNewestCamera() {
        openCamera()
        picker.swipeRight()
        sleep(1)
        XCTAssertTrue(pickerSays.contains("New. 3 free tries left"), pickerSays)
        keep("60-new-camera")
        button.tap()
        answerSystemQuestion()
        XCTAssertTrue(app.buttons["Next photo"].waitForExistence(timeout: 25))
        goOn()
        sleep(1)
        XCTAssertTrue(pickerSays.contains("2 free tries left"), pickerSays)
    }

    /// A parent says yes later, while the paid screen is still open.
    func testApprovedLater() throws {
        store.askToBuyEnabled = true
        openCamera()
        openSettings()
        app.buttons["See all cameras"].tap()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 10))
        app.buttons["buy"].tap()
        let waiting = app.alerts.buttons["OK"]
        XCTAssertTrue(waiting.waitForExistence(timeout: 10))
        keep("33-waiting-for-approval")
        waiting.tap()
        try store.approveAskToBuyTransaction(identifier: XCTUnwrap(store.allTransactions().first).identifier)
        XCTAssertTrue(app.staticTexts["The full set is open"].waitForExistence(timeout: 20))
    }

    /// iOS 27 lists the refused purchase as a paid one, so this also opens the app again and looks.
    func testParentSaysNoKeepsTheCamerasShut() throws {
        store.askToBuyEnabled = true
        openCamera()
        openSettings()
        app.buttons["See all cameras"].tap()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 10))
        app.buttons["buy"].tap()
        XCTAssertTrue(app.alerts.buttons["OK"].waitForExistence(timeout: 10))
        app.alerts.buttons["OK"].tap()
        try store.declineAskToBuyTransaction(identifier: XCTUnwrap(store.allTransactions().first).identifier)
        XCTAssertFalse(app.staticTexts["The full set is open"].waitForExistence(timeout: 10))
        app.terminate()
        app.launchArguments = ["-sameAsBefore"]
        app.launch()
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        openSettings()
        sleep(3)
        XCTAssertTrue(text("3 cameras, with photos and video").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["See all cameras"].exists)
        keep("73-parent-said-no")
    }

    /// Buys the plan from Settings and goes back there.
    private func buyAMonth() {
        openCamera()
        openSettings()
        app.buttons["See all cameras"].tap()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 15))
        buy()
        XCTAssertTrue(app.staticTexts["The full set is open"].waitForExistence(timeout: 20))
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(text("Every camera").waitForExistence(timeout: 10))
    }

    private func openAgainInSettings() {
        app.terminate()
        app.launchArguments = ["-sameAsBefore"]
        app.launch()
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        openSettings()
    }

    /// The card can't pay for the next month and there are no extra days. iOS 27 still lists that month, but it wasn't paid.
    func testUnpaidMonthClosesTheCameras() throws {
        store.billingGracePeriodIsEnabled = false
        store.shouldEnterBillingRetryOnRenewal = true
        buyAMonth()
        // The next month starts now. Letting short months pass doesn't work: the pretend store then gives up on the card within seconds.
        try store.forceRenewalOfSubscription(productIdentifier: "ohthree.all.monthly")
        sleep(5)
        openAgainInSettings()
        XCTAssertTrue(text("Update it under Manage or cancel plan").waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["See all cameras"].exists)
        keep("74-unpaid-month")
    }

    /// The plan ended by itself. Subscribing again sells a new month, and the cameras stay open.
    func testSubscribingAgainAfterThePlanEnded() throws {
        store.timeRate = .oneRenewalEveryThirtySeconds
        buyAMonth()
        try store.disableAutoRenewForTransaction(identifier: XCTUnwrap(store.allTransactions().last).identifier)
        sleep(75)
        openAgainInSettings()
        XCTAssertTrue(text("3 cameras, with photos and video").waitForExistence(timeout: 15))
        let before = store.allTransactions().count
        app.buttons["See all cameras"].tap()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 15))
        buy()
        XCTAssertTrue(app.staticTexts["The full set is open"].waitForExistence(timeout: 20))
        XCTAssertGreaterThan(store.allTransactions().count, before, "a new month was really sold")
        openAgainInSettings()
        XCTAssertTrue(text("Every camera").waitForExistence(timeout: 15))
        keep("75-subscribed-again")
    }

    /// Every button does something, and every screen has a way back.
    func testEveryButton() {
        openCamera()
        takeSinglePictures()
        let flash = app.buttons["Flash"], timer = app.buttons["Self timer"]
        XCTAssertEqual(flash.value as? String, "Auto")
        for wanted in ["On", "Off", "Auto"] { flash.tap(); XCTAssertEqual(flash.value as? String, wanted) }
        for wanted in ["3 seconds", "10 seconds", "Off"] { timer.tap(); XCTAssertEqual(timer.value as? String, wanted) }
        app.buttons["Turn camera around"].tap()
        app.buttons["Turn camera around"].tap()

        app.buttons["Options"].tap()
        XCTAssertTrue(app.staticTexts["Options"].waitForExistence(timeout: 5))
        let stamp = app.switches["Date stamp"].firstMatch
        stamp.switches.firstMatch.exists ? stamp.switches.firstMatch.tap() : stamp.tap()
        XCTAssertTrue(app.descendants(matching: .any)["Stamp example"].firstMatch.waitForNonExistence(timeout: 5))
        app.buttons["Done"].tap()
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Date stamp '")).firstMatch.exists)

        openSettings()
        for row in ["Terms", "Help", "Send feedback"] {
            XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", row)).firstMatch.exists, row)
        }
        app.buttons["Restore purchase"].tap()
        XCTAssertTrue(app.alerts.buttons["OK"].waitForExistence(timeout: 20))
        keep("34-nothing-to-restore")
        app.alerts.buttons["OK"].tap()
        app.buttons["Privacy"].tap()
        XCTAssertTrue(text("Your photos stay on your phone").waitForExistence(timeout: 5))
        sleep(1)
        keep("35-privacy")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["See all cameras"].waitForExistence(timeout: 5))
        app.buttons["See all cameras"].tap()
        XCTAssertTrue(app.buttons["Not now"].waitForExistence(timeout: 5))
        XCTAssertTrue(text("Add 8 cameras to your 3 free ones.").exists)
        app.buttons["Not now"].tap()
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()

        button.tap()
        answerSystemQuestion()
        XCTAssertTrue(app.buttons["Next photo"].waitForExistence(timeout: 25))
        app.buttons["Share"].tap()
        // The share sheet belongs to iOS and can take a while on a busy Mac. Swiping it down closes it.
        XCTAssertTrue(text("Copy").waitForExistence(timeout: 30))
        sleep(1)
        keep("36-share")
        let close = app.buttons["Close"].firstMatch
        if close.exists { close.tap() } else { app.swipeDown(velocity: .fast) }
        XCTAssertTrue(text("Copy").waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Next photo"].waitForExistence(timeout: 5))
        sleep(1)
        goOn()

        app.buttons["Album"].tap()
        XCTAssertTrue(app.buttons["Photo"].waitForExistence(timeout: 5))
        app.buttons["Photo"].tap()
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 5))
        sleep(1)
        keep("37-album-photo")
        app.buttons["Delete"].tap()
        sleep(1)
        keep("38-delete")
        XCTAssertTrue(app.alerts.buttons["Cancel"].firstMatch.exists, "there is a way back")
        app.alerts.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Nothing here yet"].waitForExistence(timeout: 5))
        app.buttons["Close"].tap()
        XCTAssertTrue(button.waitForExistence(timeout: 5))
    }

    /// One press gives the pose and the moment after it. Either one can go, and +1 switches the second one off.
    func testTheOneAfter() {
        app.launchArguments += ["-longPause"]
        openCamera()
        XCTAssertEqual(app.buttons["oneAfter"].value as? String, "On")
        button.tap()
        XCTAssertTrue(app.staticTexts["oneMore"].waitForExistence(timeout: 5), "it says that one more is coming")
        XCTAssertEqual(app.staticTexts["oneMore"].label, "Hold on, one more")
        keep("66-one-more-coming")
        XCTAssertTrue(app.staticTexts["oneMore"].exists, "the words are there long enough to read, and are in the picture above")
        XCTAssertTrue(app.buttons["Next photo"].waitForExistence(timeout: 25))
        answerSystemQuestion()
        XCTAssertTrue(text("Saved to Photos").waitForExistence(timeout: 20))
        sleep(1)
        keep("67-the-one-after")
        // Tests also see what is hidden from VoiceOver, such as the camera behind this picture, so they go by the name for tests.
        XCTAssertEqual(app.buttons["secondPicture"].label, "The one after")
        app.buttons["secondPicture"].tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5))
        sleep(1)
        keep("68-the-one-after-large")
        app.buttons["Close"].tap()
        sleep(1)
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.buttons["Delete both"].waitForExistence(timeout: 5))
        keep("69-delete-one-of-two")
        app.buttons["Delete the pose"].firstMatch.tap()
        XCTAssertTrue(app.buttons["firstPicture"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Next photo"].exists, "the other one stays")
        goOn()
        takeSinglePictures()
        button.tap()
        XCTAssertTrue(app.buttons["Next photo"].waitForExistence(timeout: 25))
        XCTAssertFalse(app.buttons["secondPicture"].exists)
        goOn()
        app.buttons["Album"].tap()
        XCTAssertTrue(app.buttons["Photo"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'Photo'")).count, 2)
    }

    /// The first picture never depends on the second.
    func testThePoseIsKeptWhenTheOneAfterFails() {
        app.launchArguments.append("-secondFails")
        openCamera()
        goToSummer()
        button.tap()
        answerSystemQuestion()
        XCTAssertTrue(app.buttons["Next photo"].waitForExistence(timeout: 25))
        XCTAssertFalse(app.alerts["Something went wrong"].exists)
        XCTAssertTrue(text("free try 1 of 3").waitForExistence(timeout: 10), "a pair is one try")

        app.terminate()
        app.launchArguments = ["-freshStart", "-secondNeverComes"]
        openCamera()
        button.tap()
        sleep(6)
        app.terminate()
        app.launchArguments = ["-sameAsBefore"]
        app.launch()
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        app.buttons["Album"].tap()
        XCTAssertTrue(app.buttons["Photo"].waitForExistence(timeout: 5), "closed during the wait, and the pose is there")
    }

    /// Tap the date, slide to a year, and the picture ages with it.
    func testYearOnTheDate() {
        openCamera()
        XCTAssertTrue(text("Tap the date").exists)
        let date = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Date stamp '")).firstMatch
        XCTAssertTrue(date.label.hasPrefix("Date stamp '03"), date.label)
        date.tap()
        let years = app.sliders["year"]
        XCTAssertTrue(years.waitForExistence(timeout: 5))
        XCTAssertFalse(text("Tap the date").exists)
        for (place, year) in [(1.0, "09"), (0.0, "98")] {
            years.adjust(toNormalizedSliderPosition: place)
            sleep(1)
            XCTAssertTrue(date.label.hasPrefix("Date stamp '\(year)"), date.label)
            keep("45-year-\(year)")
        }
        // A tap on the picture puts the years away.
        app.descendants(matching: .any)["Live picture"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        XCTAssertTrue(years.waitForNonExistence(timeout: 5))
        button.tap()
        XCTAssertTrue(app.buttons["Next photo"].waitForExistence(timeout: 25))
        answerSystemQuestion()
        sleep(1)
        keep("46-photo-from-1998")
        goOn()
        // The year is still there next time.
        app.terminate()
        app.launchArguments = ["-sameAsBefore"]
        app.launch()
        XCTAssertTrue(date.waitForExistence(timeout: 10))
        XCTAssertTrue(date.label.hasPrefix("Date stamp '98"), date.label)
    }

    func testZoomFocusAndLight() {
        openCamera()
        let picture = app.descendants(matching: .any)["Live picture"].firstMatch
        XCTAssertTrue(picture.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["zoom"].exists)
        picture.pinch(withScale: 2, velocity: 1)
        XCTAssertTrue(app.buttons["zoom"].waitForExistence(timeout: 5))
        keep("47-zoomed-in")
        app.buttons["zoom"].tap()
        XCTAssertTrue(app.buttons["zoom"].waitForNonExistence(timeout: 5))
        let middle = picture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        middle.tap()
        keep("48-focus")
        middle.press(forDuration: 0.1, thenDragTo: picture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
        keep("49-brighter")
        XCTAssertTrue(button.isEnabled)
    }

    /// The date and the price still read correctly on phones set up another way.
    func testOtherRegions() {
        for place in ["de_DE", "th_TH@calendar=buddhist", "ar_SA"] {
            app.launchArguments = ["-freshStart", "-AppleLocale", place]
            openCamera()
            XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES %@", "Date stamp '03 [0-1][0-9] [0-3][0-9]")).firstMatch.exists, place)
            app.buttons["Options"].tap()
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS '2003' OR value CONTAINS '2003'")).firstMatch.waitForExistence(timeout: 5), place)
            app.terminate()
        }
    }
}

/// The largest text an iPhone offers, with bold text and less motion.
final class LargeTextTests: AppCase {
    func testLargestText() {
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 10))
        keep("40-large-first-open")
        app.buttons["start"].tap()
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        sleep(1)
        keep("41-large-camera")
        app.buttons["Options"].tap()
        sleep(1)
        keep("42-large-options")
        XCTAssertLessThan(app.buttons["yearPicker"].firstMatch.frame.minX, 100, "the answer has a line of its own")
        app.buttons["Done"].tap()
        openSettings()
        keep("43-large-settings")
        XCTAssertTrue(app.buttons["See all cameras"].isHittable)
        app.buttons["See all cameras"].tap()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 10))
        sleep(1)
        keep("44-large-paid-screen")
        XCTAssertGreaterThan(app.scrollViews.containing(NSPredicate(format: "label == 'Shoot with the full set'")).count, 0, "the words scroll, so none get lost")
        for name in ["buy", "Not now", "Restore", "Privacy"] { XCTAssertTrue(app.buttons[name].firstMatch.isHittable, "\(name): \(app.buttons.matching(NSPredicate(format: "label == %@", name)).debugDescription)") }
        app.buttons["Not now"].tap()
        app.buttons["Privacy"].tap()
        sleep(1)
        keep("45-large-privacy")
    }
}

/// Apple's own accessibility check on every screen.
final class AccessibilityTests: AppCase {
    private var found: [String] = []

    /// Things the check reports that are fine, each with its reason.
    private func isFine(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
        switch issue.compactDescription {
        // Text grows with the person's setting up to a limit, because the camera can't scroll. LargeTextTests looks at the largest size.
        case "Dynamic Type font sizes are partially unsupported": true
        // Measured from pixels here, which trips over pictures and thin letters. RulesTests.testWordsStandOut works out the real numbers.
        case "Contrast failed": true
        default: false
        }
    }

    private func check(_ screen: String) throws {
        sleep(1)
        try app.performAccessibilityAudit { issue in
            let line = "AUDIT \(screen) | \(issue.compactDescription) | \(issue.element.map { "\($0.elementType.rawValue) \($0.label) \($0.identifier) \($0.frame)" } ?? "no element")"
            print(line)
            if !self.isFine(issue) { self.found.append(line) }
            return true
        }
    }

    func testEveryScreen() throws {
        app.launch()
        XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 10))
        try check("first open")
        app.buttons["start"].tap()
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        try check("camera")
        app.buttons["Options"].tap()
        try check("options")
        app.buttons["Done"].tap()
        openSettings()
        try check("settings")
        app.buttons["Privacy"].tap()
        try check("privacy")
        app.buttons["Close"].firstMatch.tap()
        sleep(1)
        app.buttons["See all cameras"].tap()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 10))
        try check("paid screen")
        app.buttons["Not now"].tap()
        sleep(1)
        app.buttons["Close"].firstMatch.tap()
        sleep(1)
        app.buttons["Done"].tap()
        sleep(1)
        button.tap()
        XCTAssertTrue(app.buttons["goAhead"].waitForExistence(timeout: 25), "the app explains the Photos question first")
        try check("before the Photos question")
        answerSystemQuestion()
        XCTAssertTrue(app.buttons["Next photo"].waitForExistence(timeout: 25))
        try check("photo taken")
        goOn()
        app.buttons["Album"].tap()
        try check("album")
        app.buttons["Photo"].firstMatch.tap()
        try check("album photo")
        XCTAssertEqual(found, [], found.joined(separator: "\n"))
    }

    func testCameraOffScreen() throws {
        app.launchArguments.append("-cameraRefused")
        app.launch()
        app.buttons["start"].tap()
        XCTAssertTrue(app.buttons["Open iPhone Settings"].waitForExistence(timeout: 5))
        try check("camera off")
        XCTAssertEqual(found, [], found.joined(separator: "\n"))
    }
}

/// Five minutes of random tapping, three times. The numbers are fixed, so a crash can be repeated.
final class RandomTappingTests: AppCase {
    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 { // splitmix64
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private func tapAround(seed: UInt64) {
        var dice = Dice(state: seed)
        app.launch()
        app.buttons["start"].tap()
        let end = Date.now.addingTimeInterval(300)
        var taps = 0
        while Date.now < end {
            if app.state != .runningForeground {
                XCTAssertNotEqual(app.state, .notRunning, "crashed after \(taps) taps, seed \(seed)")
                app.activate()
            }
            let spot = app.coordinate(withNormalizedOffset: CGVector(dx: .random(in: 0.02...0.98, using: &dice), dy: .random(in: 0.04...0.98, using: &dice)))
            switch Int.random(in: 0..<10, using: &dice) {
            case 0: spot.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: .random(in: 0...1, using: &dice), dy: 0.7)))
            case 1: spot.doubleTap()
            default: spot.tap()
            }
            taps += 1
        }
        print("random tapping: \(taps) taps, seed \(seed)")
        keep("50-after-random-\(seed)")
        app.activate()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "isEnabled == true")).firstMatch.exists, "stuck screen")
        XCTAssertGreaterThan(taps, 60)
    }

    func testRandomOne() { tapAround(seed: 3) }
    func testRandomTwo() { tapAround(seed: 12) }
    func testRandomThree() { tapAround(seed: 24) }
}
