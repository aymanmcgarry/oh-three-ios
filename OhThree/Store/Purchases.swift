import Observation
import StoreKit

/// Two ways to pay, one thing unlocked: all ten cameras and video. Apple handles the rest.
@MainActor
@Observable
final class Purchases {
    enum Plan: String { case yearly, once }
    enum Shelf { case loading, ready, failed }
    enum Outcome: Equatable { case bought, cancelled, waiting, failed(String) }

    nonisolated static let yearlyID = "ohthree.all.yearly"
    nonisolated static let onceID = "ohthree.all.once"

    private(set) var plan: Plan?
    private(set) var yearly: Product?
    private(set) var once: Product?
    private(set) var shelf: Shelf = .loading
    /// True until Apple has told us once what this person owns.
    private(set) var isChecking = true

    var isPaid: Bool { plan != nil }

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
            let products = try await Product.products(for: [Self.yearlyID, Self.onceID])
            yearly = products.first { $0.id == Self.yearlyID }
            once = products.first { $0.id == Self.onceID }
            shelf = yearly != nil && once != nil ? .ready : .failed
        } catch { shelf = .failed }
    }

    func refresh() async {
        var found: Plan?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result, transaction.revocationDate == nil else { continue }
            if transaction.productID == Self.onceID { found = .once }
            if transaction.productID == Self.yearlyID, found == nil { found = .yearly }
        }
        plan = found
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
