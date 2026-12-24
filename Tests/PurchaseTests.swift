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
