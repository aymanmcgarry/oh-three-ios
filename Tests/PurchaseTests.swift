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

    /// The test store takes a moment to pass changes on.
    private func waitUntilFree(_ shop: Purchases) async {
        for _ in 0..<40 {
            await shop.refresh()
            if !shop.isPaid { return }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    func testPriceLoads() async throws {
        _ = try session()
        let shop = Purchases()
        await shop.load()
        XCTAssertEqual(shop.shelf, .ready)
        XCTAssertEqual(shop.product?.price, 14.99)
        XCTAssertEqual(shop.product?.type, .nonConsumable)
        XCTAssertFalse(shop.isPaid)
    }

    func testPaidOnceIsForGoodUntilRefunded() async throws {
        let store = try session()
        let shop = Purchases()
        await shop.load()
        let result = await shop.buy(try XCTUnwrap(shop.product))
        XCTAssertEqual(result, .bought)
        XCTAssertTrue(shop.isPaid)
        let bought = try XCTUnwrap(store.allTransactions().first)
        try store.refundTransaction(identifier: bought.identifier)
        await waitUntilFree(shop)
        XCTAssertFalse(shop.isPaid)
    }
}
