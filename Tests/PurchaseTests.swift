import StoreKit
import StoreKitTest
import XCTest
@testable import OhThree

@MainActor
final class PurchaseTests: XCTestCase {
    private func session() throws -> SKTestSession {
        let store = try SKTestSession(configurationFileNamed: "OhThree")
        store.resetToDefaultState()
        store.clearTransactions()
        store.disableDialogs = true
        return store
    }

    func testBothPricesLoad() async throws {
        _ = try session()
        let shop = Purchases()
        await shop.load()
        XCTAssertEqual(shop.shelf, .ready)
        XCTAssertEqual(shop.yearly?.price, 6.99)
        XCTAssertEqual(shop.once?.price, 14.99)
        XCTAssertNil(shop.plan)
    }

    func testYearlyUnlocksAndEnds() async throws {
        let store = try session()
        let shop = Purchases()
        await shop.load()
        let result = await shop.buy(try XCTUnwrap(shop.yearly))
        XCTAssertEqual(result, .bought)
        XCTAssertEqual(shop.plan, .yearly)
        try store.expireSubscription(productIdentifier: Purchases.yearlyID)
        await shop.refresh()
        XCTAssertNil(shop.plan)
    }

    func testPaidOnceIsForGoodUntilRefunded() async throws {
        let store = try session()
        let shop = Purchases()
        await shop.load()
        let result = await shop.buy(try XCTUnwrap(shop.once))
        XCTAssertEqual(result, .bought)
        XCTAssertEqual(shop.plan, .once)
        let bought = try XCTUnwrap(store.allTransactions().first)
        try store.refundTransaction(identifier: bought.identifier)
        await shop.refresh()
        XCTAssertNil(shop.plan)
    }
}
