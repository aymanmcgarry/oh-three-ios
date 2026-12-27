import StoreKit
import StoreKitTest
import XCTest
@testable import OhThree

@MainActor
final class PurchaseTests: XCTestCase {
    private var store: SKTestSession!

    override func setUp() async throws {
        store = try SKTestSession(configurationFileNamed: "OhThree")
        store.resetToDefaultState()
        store.clearTransactions()
        store.disableDialogs = true
    }

    override func tearDown() async throws {
        store.resetToDefaultState()
        store.clearTransactions()
    }

    /// The test store takes a moment to pass changes on.
    private func wait(_ shop: Purchases, untilPaid wanted: Bool) async {
        for _ in 0..<40 {
            await shop.refresh()
            if shop.isPaid == wanted { return }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    private func openShop() async -> Purchases {
        let shop = Purchases()
        await shop.load()
        return shop
    }

    func testPriceComesFromApple() async throws {
        let shop = await openShop()
        XCTAssertEqual(shop.shelf, .ready)
        XCTAssertEqual(shop.product?.price, Decimal(string: "4.99"))
        XCTAssertEqual(shop.product?.type, .autoRenewable)
        let period = try XCTUnwrap(shop.product?.subscription?.subscriptionPeriod)
        XCTAssertEqual(period.unit, .month)
        XCTAssertEqual(period.value, 1, "the paid screen says a month")
        XCTAssertNil(shop.product?.subscription?.introductoryOffer, "no trial is promised, so there must not be one")
        XCTAssertEqual(shop.plan, .none)
        XCTAssertFalse(shop.isPaid)
        XCTAssertFalse(shop.isChecking)
    }

    func testRefundClosesTheCameras() async throws {
        let shop = await openShop()
        let result = await shop.buy(try XCTUnwrap(shop.product))
        XCTAssertEqual(result, .bought)
        XCTAssertTrue(shop.isPaid)
        guard case .renews(let day?) = shop.plan else { return XCTFail("\(shop.plan)") }
        XCTAssertGreaterThan(day, .now)
        let bought = try XCTUnwrap(store.allTransactions().first)
        try store.refundTransaction(identifier: bought.identifier)
        await wait(shop, untilPaid: false)
        XCTAssertFalse(shop.isPaid)
    }

    /// Cancelled, but the month is paid for.
    func testCancelledPlanStaysOpenUntilItsLastDay() async throws {
        let shop = await openShop()
        _ = await shop.buy(try XCTUnwrap(shop.product))
        try store.disableAutoRenewForTransaction(identifier: XCTUnwrap(store.allTransactions().first).identifier)
        for _ in 0..<40 {
            await shop.refresh()
            if case .ends = shop.plan { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        guard case .ends(let day?) = shop.plan else { return XCTFail("\(shop.plan)") }
        XCTAssertGreaterThan(day, .now)
        XCTAssertTrue(shop.isPaid)
        try store.expireSubscription(productIdentifier: Purchases.productID)
        await wait(shop, untilPaid: false)
        XCTAssertFalse(shop.isPaid)
        XCTAssertEqual(shop.plan, .none)
    }

    func testRenewalKeepsTheCamerasOpen() async throws {
        let shop = await openShop()
        _ = await shop.buy(try XCTUnwrap(shop.product))
        try store.forceRenewalOfSubscription(productIdentifier: Purchases.productID)
        try await Task.sleep(for: .seconds(2))
        await shop.refresh()
        XCTAssertTrue(shop.isPaid)
        XCTAssertGreaterThan(store.allTransactions().count, 1)
    }

    /// The card is refused and there is no grace period: the free cameras stay, and Settings says why.
    func testRefusedCardClosesTheCamerasAndSaysWhy() async throws {
        let shop = await openShop()
        _ = await shop.buy(try XCTUnwrap(shop.product))
        store.billingGracePeriodIsEnabled = false
        store.shouldEnterBillingRetryOnRenewal = true
        try store.forceRenewalOfSubscription(productIdentifier: Purchases.productID)
        await wait(shop, untilPaid: false)
        XCTAssertFalse(shop.isPaid)
        XCTAssertEqual(shop.plan, .paymentProblem(stillOpen: false))
        // Paying the bill opens them again by itself.
        store.shouldEnterBillingRetryOnRenewal = false
        try store.resolveIssueForTransaction(identifier: XCTUnwrap(store.allTransactions().last).identifier)
        await wait(shop, untilPaid: true)
        XCTAssertTrue(shop.isPaid)
    }

    func testGracePeriodKeepsTheCamerasOpen() async throws {
        let shop = await openShop()
        _ = await shop.buy(try XCTUnwrap(shop.product))
        store.billingGracePeriodIsEnabled = true
        store.shouldEnterBillingRetryOnRenewal = true
        try store.forceRenewalOfSubscription(productIdentifier: Purchases.productID)
        for _ in 0..<40 {
            await shop.refresh()
            if case .paymentProblem = shop.plan { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        XCTAssertEqual(shop.plan, .paymentProblem(stillOpen: true))
        XCTAssertTrue(shop.isPaid)
    }

    /// Someone whose plan ran out can start again.
    func testComingBack() async throws {
        let shop = await openShop(), product = try XCTUnwrap(shop.product)
        _ = await shop.buy(product)
        try store.expireSubscription(productIdentifier: Purchases.productID)
        await wait(shop, untilPaid: false)
        let foundNothing = await shop.restore()
        XCTAssertFalse(foundNothing)
        let again = await shop.buy(product)
        XCTAssertEqual(again, .bought)
        XCTAssertTrue(shop.isPaid)
    }

    func testCancelChangesNothing() async throws {
        let shop = await openShop()
        try await store.setSimulatedError(.generic(.userCancelled), forAPI: .purchase)
        let result = await shop.buy(try XCTUnwrap(shop.product))
        XCTAssertEqual(result, .cancelled, "Cancelling must not show a message")
        XCTAssertFalse(shop.isPaid)
    }

    func testFailedPaymentSaysSoAndCanBeTriedAgain() async throws {
        let shop = await openShop(), product = try XCTUnwrap(shop.product)
        try await store.setSimulatedError(.generic(.networkError(URLError(.notConnectedToInternet))), forAPI: .purchase)
        guard case .failed = await shop.buy(product) else { return XCTFail("should have failed") }
        XCTAssertFalse(shop.isPaid)
        try await store.setSimulatedError(nil, forAPI: .purchase)
        store.resetToDefaultState()
        store.disableDialogs = true
        // The test store takes a moment to forget the error.
        var again = await shop.buy(product)
        for _ in 0..<20 where again != .bought { try await Task.sleep(for: .milliseconds(250)); again = await shop.buy(product) }
        XCTAssertEqual(again, .bought)
        XCTAssertTrue(shop.isPaid)
    }

    func testParentApproves() async throws {
        let shop = await openShop()
        store.askToBuyEnabled = true
        let result = await shop.buy(try XCTUnwrap(shop.product))
        XCTAssertEqual(result, .waiting)
        XCTAssertFalse(shop.isPaid)
        let asked = try XCTUnwrap(store.allTransactions().first)
        try store.approveAskToBuyTransaction(identifier: asked.identifier)
        await wait(shop, untilPaid: true)
        XCTAssertTrue(shop.isPaid)
    }

    func testParentSaysNo() async throws {
        let shop = await openShop()
        store.askToBuyEnabled = true
        _ = await shop.buy(try XCTUnwrap(shop.product))
        let asked = try XCTUnwrap(store.allTransactions().first)
        try store.declineAskToBuyTransaction(identifier: asked.identifier)
        try await Task.sleep(for: .seconds(2))
        await shop.refresh()
        XCTAssertFalse(shop.isPaid)
    }

    /// Apple stops the purchase, for example to have new terms accepted, and it goes through later.
    func testInterruptedPurchaseFinishesLaterAndIsPaidOnce() async throws {
        let shop = await openShop()
        store.interruptedPurchasesEnabled = true
        let result = await shop.buy(try XCTUnwrap(shop.product))
        XCTAssertNotEqual(result, .bought)
        XCTAssertFalse(shop.isPaid)
        let held = try XCTUnwrap(store.allTransactions().first)
        store.interruptedPurchasesEnabled = false
        try store.resolveIssueForTransaction(identifier: held.identifier)
        await wait(shop, untilPaid: true)
        XCTAssertTrue(shop.isPaid)
        XCTAssertEqual(store.allTransactions().filter { $0.state == .purchased }.count, 1)
    }

    /// Deleting and reinstalling leaves only what Apple remembers. A brand-new shop stands in for that.
    func testRestore() async throws {
        let empty = await openShop()
        let foundNothing = await empty.restore()
        XCTAssertFalse(foundNothing)
        _ = await empty.buy(try XCTUnwrap(empty.product))
        let reinstalled = Purchases()
        let found = await reinstalled.restore()
        XCTAssertTrue(found)
        XCTAssertTrue(reinstalled.isPaid)
    }

    /// Someone subscribes, stops the renewal and never leaves the app. When the month is over, the paid cameras lock at the next press.
    /// Nothing here asks the shop to look again: that is the app's own job. Apple's news is off, because on a real iPhone none comes then.
    func testAMonthThatRunsOutWhileTheAppStaysOpen() async throws {
        executionTimeAllowance = 300
        store.timeRate = .oneRenewalEveryThirtySeconds
        // Other tests leave half-made clips behind, and the app would put those in the album.
        try? FileManager.default.removeItem(at: Album.unfinished)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "month"))
        defaults.removePersistentDomain(forName: "month")
        for id in [CameraLook.ID.beach, .tape] { for _ in 1...3 { FreeTries(defaults: defaults).use(.look(id), paid: false) } }
        let model = AppModel(defaults: defaults, folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), purchases: Purchases(hearsNews: false))
        await model.purchases.load()
        await model.startShooting()
        model.prefs.oneAfter = false
        model.choose(.beach)
        let bought = await model.purchases.buy(try XCTUnwrap(model.purchases.product))
        XCTAssertEqual(bought, .bought)
        try store.disableAutoRenewForTransaction(identifier: XCTUnwrap(store.allTransactions().last).identifier)

        func press() async throws {
            model.finished = nil
            model.payReason = nil
            model.pressButton()
            for _ in 0..<400 where model.finished == nil && model.payReason == nil { try await Task.sleep(for: .milliseconds(50)) }
            for _ in 0..<400 where model.isTaking { try await Task.sleep(for: .milliseconds(50)) }
            try await Task.sleep(for: .milliseconds(100))
        }
        try await press()
        XCTAssertNotNil(model.finished, "paid for, so it takes the picture")
        XCTAssertNil(model.finished?.note)
        try await Task.sleep(for: .seconds(75))
        let isSaved = await model.saveCopy(of: .forTests, look: .look(.tape)) == .saved
        XCTAssertFalse(isSaved, "a copy needs the plan as well")
        try await press()
        XCTAssertNil(model.finished)
        XCTAssertEqual(model.payReason, .triesUsed(.beach))
        XCTAssertEqual(model.status(for: model.look), "No free tries left")
        XCTAssertEqual(model.album.items.count, 1)
    }

    /// The same for the press alone, because the copy above has already made the app look.
    func testThePressNoticesTheEndOfTheMonth() async throws {
        executionTimeAllowance = 300
        store.timeRate = .oneRenewalEveryThirtySeconds
        let shop = Purchases(hearsNews: false)
        await shop.load()
        _ = await shop.buy(try XCTUnwrap(shop.product))
        try store.disableAutoRenewForTransaction(identifier: XCTUnwrap(store.allTransactions().last).identifier)
        try await Task.sleep(for: .seconds(75))
        XCTAssertTrue(shop.isPaid, "nobody has looked yet")
        await shop.refreshIfNeeded()
        XCTAssertFalse(shop.isPaid)
        XCTAssertEqual(shop.plan, .none)
    }

    /// Coming back to the app is a reason to look too, also when Apple sent no news.
    func testComingBackToTheAppLooksAgain() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "back"))
        defaults.removePersistentDomain(forName: "back")
        let model = AppModel(defaults: defaults, folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), purchases: Purchases(hearsNews: false))
        await model.purchases.load()
        _ = await model.purchases.buy(try XCTUnwrap(model.purchases.product))
        try store.expireSubscription(productIdentifier: Purchases.productID)
        try await Task.sleep(for: .seconds(3))
        XCTAssertTrue(model.purchases.isPaid, "nobody has looked yet")
        for _ in 0..<10 where model.purchases.isPaid {
            model.becameActive()
            try await Task.sleep(for: .seconds(1))
        }
        XCTAssertFalse(model.purchases.isPaid)
        XCTAssertEqual(model.purchases.plan, .none)
    }

    /// What happens outside the app reaches it without anyone asking.
    func testTheAppHearsOfApprovalsAndRefundsByItself() async throws {
        let shop = await openShop()
        store.askToBuyEnabled = true
        _ = await shop.buy(try XCTUnwrap(shop.product))
        let asked = try XCTUnwrap(store.allTransactions().first)
        try store.approveAskToBuyTransaction(identifier: asked.identifier)
        for _ in 0..<120 where !shop.isPaid { try await Task.sleep(for: .milliseconds(250)) }
        XCTAssertTrue(shop.isPaid)
        try store.refundTransaction(identifier: XCTUnwrap(store.allTransactions().first).identifier)
        for _ in 0..<120 where shop.isPaid { try await Task.sleep(for: .milliseconds(250)) }
        XCTAssertFalse(shop.isPaid)
    }

    func testStoreOutOfReach() async throws {
        let shop = await openShop()
        _ = await shop.buy(try XCTUnwrap(shop.product))
        try await store.setSimulatedError(.generic(.networkError(URLError(.notConnectedToInternet))), forAPI: .loadProducts)
        let offline = await openShop()
        XCTAssertEqual(offline.shelf, .failed, "shows Try again, not an empty price")
        XCTAssertTrue(offline.isPaid, "people who paid stay unlocked")
        try await store.setSimulatedError(nil, forAPI: .loadProducts)
        await offline.load()
        XCTAssertEqual(offline.shelf, .ready)
    }
}
