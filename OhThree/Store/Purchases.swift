import Observation
import StoreKit

/// One payment, once, for the seven paid cameras. No subscription. Apple handles the rest.
@MainActor
@Observable
final class Purchases {
    enum Shelf { case loading, ready, failed }
    enum Outcome: Equatable { case bought, cancelled, waiting, failed(String) }

    nonisolated static let productID = "ohthree.all.once"

    private(set) var isPaid = false
    private(set) var product: Product?
    private(set) var shelf: Shelf = .loading
    /// True until Apple has told us once what this person owns.
    private(set) var isChecking = true

    @ObservationIgnored private var updates: Task<Void, Never>?

    init() {
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                await self?.refresh()
            }
        }
    }

    deinit { updates?.cancel() }

    func load() async {
        await refresh()
        shelf = .loading
        do {
            product = try await Product.products(for: [Self.productID]).first
            shelf = product != nil ? .ready : .failed
        } catch { shelf = .failed }
    }

    func refresh() async {
        var found = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result, transaction.revocationDate == nil else { continue }
            if transaction.productID == Self.productID { found = true }
        }
        isPaid = found
        isChecking = false
    }

    func buy(_ product: Product) async -> Outcome {
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                await transaction.finish()
                await refresh()
                return .bought
            case .success(.unverified):
                return .failed("Apple couldn’t confirm this purchase. You have not been given the cameras yet. Try Restore in a minute.")
            case .userCancelled: return .cancelled
            case .pending: return .waiting
            @unknown default: return .cancelled
            }
        } catch { return .failed("The purchase didn’t go through. Try again in a moment.") }
    }

    /// Returns true when something was found.
    func restore() async -> Bool {
        try? await AppStore.sync()
        await refresh()
        return isPaid
    }
}
