import StoreKit
import XCTest
@testable import OhThree

/// What the app makes of everything Apple can say about the plan. PurchaseTests does the same with Apple's own test store, as far as that goes.
@MainActor
final class StoreRulesTests: XCTestCase {
    private var store: PretendStore { .now }
    private let day = 86_400.0

    override func setUp() async throws { PretendStore.now = PretendStore(); AppStore.syncs = 0 }

    private func have(_ month: Transaction, state: Product.SubscriptionInfo.RenewalState = .subscribed, renews: Bool = true) {
        store.owned = [.verified(month)]
        store.latest = month
        store.status = [.init(state: state, transaction: month, renews: renews)]
    }

    private func look() async -> Purchases {
        let shop = Purchases()
        await shop.refresh()
        return shop
    }

    private func soon(_ what: String, _ isTrue: () -> Bool) async {
        for _ in 0..<200 where !isTrue() { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(isTrue(), what)
    }

    func testNothingBought() async {
        let shop = Purchases()
        XCTAssertTrue(shop.isChecking)
        XCTAssertFalse(shop.isPaid)
        XCTAssertEqual(shop.shelf, .loading)
        await shop.load()
        XCTAssertFalse(shop.isChecking)
        XCTAssertFalse(shop.isPaid)
        XCTAssertEqual(shop.plan, .none)
        XCTAssertEqual(shop.shelf, .ready)
        XCTAssertEqual(shop.product?.id, "ohthree.all.monthly")
    }

    func testARunningPlan() async {
        let end = Date.now + 20 * day
        have(.init(ends: end))
        let shop = await look()
        XCTAssertTrue(shop.isPaid)
        XCTAssertEqual(shop.plan, .renews(end))
    }

    func testACancelledPlanSaysUntilWhen() async {
        let end = Date.now + 5 * day
        have(.init(ends: end), renews: false)
        let shop = await look()
        XCTAssertTrue(shop.isPaid)
        XCTAssertEqual(shop.plan, .ends(end))
    }

    func testWhatDoesNotCount() async {
        have(.init(ends: .now + day, revoked: .now - 10))
        var shop = await look()
        XCTAssertFalse(shop.isPaid, "paid back")
        have(.init(productID: "something.else", ends: .now + day))
        shop = await look()
        XCTAssertFalse(shop.isPaid, "another product")
        store.owned = [.unverified(.init(ends: .now + day))]
        shop = await look()
        XCTAssertFalse(shop.isPaid, "not signed by Apple")
        have(.init(ends: .now + day), state: .init(rawValue: 0))
        shop = await look()
        XCTAssertFalse(shop.isPaid, "a parent said no")
        XCTAssertEqual(shop.plan, .none)
    }

    func testTheCardIsRefused() async {
        have(.init(ends: .now + day), state: .inBillingRetryPeriod)
        var shop = await look()
        XCTAssertFalse(shop.isPaid)
        XCTAssertEqual(shop.plan, .paymentProblem(stillOpen: false))
        have(.init(ends: .now + day), state: .inGracePeriod)
        shop = await look()
        XCTAssertTrue(shop.isPaid)
        XCTAssertEqual(shop.plan, .paymentProblem(stillOpen: true))
        // Apple no longer lists the month. The last purchase and the price list each lead to the reason.
        have(.init(ends: .now - day), state: .inBillingRetryPeriod)
        store.owned = []
        shop = await look()
        XCTAssertEqual(shop.plan, .paymentProblem(stillOpen: false))
        store.latest = nil
        await shop.load()
        XCTAssertEqual(shop.plan, .paymentProblem(stillOpen: false))
    }

    func testOnlyOurPlansStateCounts() async {
        have(.init(ends: .now + day))
        store.status = [.init(state: .inBillingRetryPeriod, transaction: .init(productID: "something.else", ends: nil), renews: false)] + store.status
        let shop = await look()
        XCTAssertTrue(shop.isPaid)
    }

    /// No connection: whoever paid stays open, and the price page offers to try again.
    func testOffline() async {
        have(.init(ends: .now + day))
        store.status = []
        store.isReachable = false
        let shop = Purchases()
        await shop.load()
        XCTAssertTrue(shop.isPaid)
        XCTAssertEqual(shop.shelf, .failed)
        XCTAssertNil(shop.product)
        store.isReachable = true
        store.priceDelay = .milliseconds(200)
        let again = Task { await shop.load() }
        try? await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(shop.shelf, .loading, "Try again shows that it is trying")
        await again.value
        XCTAssertEqual(shop.shelf, .ready)
    }

    /// The month runs out while the app stays open. Apple says nothing then, so the next press has to look.
    func testAMonthThatRunsOutWhileTheAppIsOpen() async {
        have(.init(ends: .now + 0.4), renews: false)
        let shop = await look()
        XCTAssertTrue(shop.isPaid)
        store.owned = []
        store.status = []
        let looks = store.looks
        await shop.refreshIfNeeded()
        XCTAssertTrue(shop.isPaid, "not over yet")
        XCTAssertEqual(store.looks, looks, "and no reason to ask")
        try? await Task.sleep(for: .milliseconds(500))
        await shop.refreshIfNeeded()
        XCTAssertFalse(shop.isPaid)
        let after = store.looks
        await shop.refreshIfNeeded()
        XCTAssertEqual(store.looks, after, "nothing bought is no reason to ask again")
    }

    /// Whoever paid gets in at once, also when the price list takes its time.
    func testAPlanOpensBeforeThePriceIsThere() async {
        have(.init(ends: .now + day))
        store.priceDelay = .seconds(2)
        let shop = Purchases()
        let loading = Task { await shop.load() }
        try? await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue(shop.isPaid)
        XCTAssertEqual(shop.shelf, .loading)
        await loading.value
        XCTAssertEqual(shop.shelf, .ready)
    }

    func testTheFirstPressAsksWhenNobodyHasYet() async {
        have(.init(ends: .now + day))
        let shop = Purchases()
        await shop.refreshIfNeeded()
        XCTAssertTrue(shop.isPaid)
    }

    /// Apple takes its time. The press goes on after two seconds, and the late answer still counts.
    func testASlowAnswer() async {
        have(.init(ends: .now + day))
        store.delay = .seconds(3)
        let shop = Purchases(), began = ContinuousClock.now
        await shop.refreshIfNeeded()
        let waited = began.duration(to: .now)
        XCTAssertGreaterThan(waited, .seconds(1.8))
        XCTAssertLessThan(waited, .seconds(2.6))
        XCTAssertFalse(shop.isPaid)
        await soon("the late answer") { shop.isPaid }
    }

    /// Two looks at once, and the older one answers last.
    func testAnOldAnswerNeverWins() async {
        store.delay = .milliseconds(400)
        let shop = Purchases()
        let old = Task { await shop.refresh() }
        try? await Task.sleep(for: .milliseconds(50))
        store.delay = .zero
        have(.init(ends: .now + day))
        await shop.refresh()
        XCTAssertTrue(shop.isPaid)
        await old.value
        XCTAssertTrue(shop.isPaid)
    }

    func testNewsFromAppleIsHeard() async {
        let shop = await look()
        let month = Transaction(id: 7, ends: .now + day)
        have(month)
        store.transactionNews.continuation.yield(.verified(month))
        await soon("a purchase from elsewhere") { shop.isPaid }
        XCTAssertEqual(store.finished, [7])
        store.owned = []
        store.status = []
        store.statusNews.continuation.yield(.init(state: .expired, transaction: month, renews: false))
        await soon("the end of it") { !shop.isPaid }
    }

    func testATestCanSwitchTheNewsOff() async {
        let shop = Purchases(hearsNews: false)
        have(.init(ends: .now + day))
        store.transactionNews.continuation.yield(store.owned[0])
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertFalse(shop.isPaid)
    }

    // MARK: Buying

    private func shopWithPrice() async throws -> (Purchases, Product) {
        let shop = Purchases()
        await shop.load()
        return (shop, try XCTUnwrap(shop.product))
    }

    func testBuying() async throws {
        let (shop, product) = try await shopWithPrice()
        let end = Date.now + 30 * day, month = Transaction(id: 3, ends: end)
        store.answers = [.success(.verified(month))]
        have(month)
        let result = await shop.buy(product)
        XCTAssertEqual(result, .bought)
        XCTAssertTrue(shop.isPaid)
        XCTAssertEqual(shop.plan, .renews(end))
        XCTAssertEqual(store.finished, [3])
        XCTAssertEqual(store.purchases, 1)
    }

    /// The cameras open as soon as Apple confirms, also when its list is slow, and the end of that month is known.
    func testBuyingOpensAtOnce() async throws {
        let (shop, product) = try await shopWithPrice()
        store.answers = [.success(.verified(.init(ends: .now + 1)))]
        store.delay = .seconds(2)
        let buying = Task { await shop.buy(product) }
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(shop.isPaid)
        try? await Task.sleep(for: .milliseconds(900))
        store.delay = .zero
        await shop.refreshIfNeeded()
        XCTAssertFalse(shop.isPaid, "that month is over")
        _ = await buying.value
    }

    /// A look that began before the purchase must not close the cameras again.
    func testALookFromBeforeThePurchaseDoesNotCount() async throws {
        let (shop, product) = try await shopWithPrice()
        store.delay = .milliseconds(300)
        let old = Task { await shop.refresh() }
        try? await Task.sleep(for: .milliseconds(50))
        store.delay = .seconds(1)
        let month = Transaction(ends: .now + day)
        store.answers = [.success(.verified(month))]
        have(month)
        let buying = Task { await shop.buy(product) }
        await old.value
        XCTAssertTrue(shop.isPaid)
        _ = await buying.value
        XCTAssertTrue(shop.isPaid)
    }

    func testNotBuying() async throws {
        let (shop, product) = try await shopWithPrice()
        store.answers = [.userCancelled, .pending, .success(.unverified(.init(ends: .now + day)))]
        var result = await shop.buy(product)
        XCTAssertEqual(result, .cancelled)
        result = await shop.buy(product)
        XCTAssertEqual(result, .waiting)
        result = await shop.buy(product)
        XCTAssertEqual(result, .failed("Apple couldn’t confirm this purchase. The cameras are not open yet. Try Restore in a minute."))
        result = await shop.buy(product)
        XCTAssertEqual(result, .failed("The purchase didn’t go through. Try again in a moment."))
        XCTAssertFalse(shop.isPaid)
        XCTAssertEqual(store.finished, [])
        XCTAssertEqual(store.purchases, 4)
    }

    /// iOS 27 can answer with the month that already ended. Then it asks once more, and never says that it sold something when it didn't.
    func testTheOldMonthIsNotSoldAgain() async throws {
        let (shop, product) = try await shopWithPrice()
        let old = Transaction(id: 1, ends: .now - day), new = Transaction(id: 2, ends: .now + day)
        store.answers = [.success(.verified(old)), .success(.verified(new))]
        have(new)
        var result = await shop.buy(product)
        XCTAssertEqual(result, .bought)
        XCTAssertEqual(store.finished, [1, 2])
        store.owned = []
        store.status = []
        await shop.refresh()
        store.answers = [.success(.verified(old)), .success(.verified(old))]
        result = await shop.buy(product)
        XCTAssertEqual(result, .failed("The purchase didn’t go through. Try again in a moment."))
        XCTAssertFalse(shop.isPaid)
    }

    func testRestore() async {
        let shop = await look()
        var found = await shop.restore()
        XCTAssertFalse(found)
        have(.init(ends: .now + day))
        found = await shop.restore()
        XCTAssertTrue(found)
        XCTAssertEqual(AppStore.syncs, 2)
    }
}
