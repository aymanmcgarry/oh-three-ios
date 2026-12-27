import Observation
import StoreKit

/// One plan, paid monthly, that opens every camera. Apple keeps the record and handles the money.
@MainActor
@Observable
final class Purchases {
    enum Shelf { case loading, ready, failed }
    enum Outcome: Equatable { case bought, cancelled, waiting, failed(String) }

    /// Where the plan stands, for the line in Settings.
    enum Plan: Equatable {
        case none
        case renews(Date?)
        /// Cancelled, but paid for until this day.
        case ends(Date?)
        /// Apple couldn't take the money. During Apple's grace period the cameras stay open.
        case paymentProblem(stillOpen: Bool)
    }

    nonisolated static let productID = "ohthree.all.monthly"

    private(set) var isPaid = false
    private(set) var plan: Plan = .none
    private(set) var product: Product?
    private(set) var shelf: Shelf = .loading
    /// True until Apple has told us once what this person has.
    private(set) var isChecking = true
    @ObservationIgnored private var paidUntil: Date?
    /// Several looks can run at once. An older one that finishes late must not overwrite a newer answer.
    @ObservationIgnored private var looksStarted = 0
    @ObservationIgnored private var newestAnswer = 0
    @ObservationIgnored private var updates: [Task<Void, Never>] = []

    /// Apple doesn't always say that a month is over. Tests switch its news off, to see that the app finds out by itself.
    init(hearsNews: Bool = true) {
        guard hearsNews else { return }
        updates = [
            Task { [weak self] in
                for await result in Transaction.updates {
                    if case .verified(let transaction) = result { await transaction.finish() }
                    await self?.refresh()
                }
            },
            Task { [weak self] in
                for await _ in Product.SubscriptionInfo.Status.updates { await self?.refresh() }
            },
        ]
    }

    deinit { updates.forEach { $0.cancel() } }

    func load() async {
        shelf = .loading
        Task { await refresh() }
        product = await answer(within: .seconds(20)) { try? await Product.products(for: [Self.productID]).first } ?? nil
        shelf = product != nil ? .ready : .failed
        await answer(within: .seconds(5)) { await self.refresh() }
    }

    /// Asks again only when the last answer may be out of date, such as a plan that ran out while the app was open.
    /// The App Store can be slow to answer, and nobody should miss a photo because of that, so this waits two seconds at most.
    func refreshIfNeeded() async {
        if isChecking || (isPaid && (paidUntil ?? .distantFuture) <= .now) { await answer(within: .seconds(2)) { await self.refresh() } }
    }

    /// The answer, or nil when it takes too long. The work carries on, so a late answer still counts.
    @discardableResult
    private func answer<T: Sendable>(within limit: Duration, _ work: @escaping @MainActor @Sendable () async -> T) async -> T? {
        let (answers, line) = AsyncStream.makeStream(of: T?.self)
        Task { line.yield(await work()); line.finish() }
        let clock = Task { try? await Task.sleep(for: limit); line.yield(nil); line.finish() }
        defer { clock.cancel() }
        for await first in answers { return first }
        return nil
    }

    func refresh() async {
        looksStarted += 1
        let turn = looksStarted
        var found: Transaction?
        // Apple leaves out plans that have run out or were refunded, and keeps ones in the grace period.
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result, transaction.productID == Self.productID, transaction.revocationDate == nil else { continue }
            found = transaction
        }
        let status = await planStatus(of: found)
        // iOS 27 lists a purchase that a parent refused as if it were paid. Only its state gives it away: 0, while every real state is 1 to 5.
        // It also still lists a month that the card couldn't pay for. Apple's grace period has its own state and stays open.
        if let state = status?.state, state.rawValue == 0 || state == .inBillingRetryPeriod { found = nil }
        let plan = currentPlan(found, status)
        trace("plan: look \(turn), state \(status?.state.rawValue ?? -1), price list \(product != nil), open \(found != nil)")
        guard turn > newestAnswer else { return }
        newestAnswer = turn
        isPaid = found != nil
        paidUntil = found?.expirationDate
        self.plan = plan
        isChecking = false
    }

    /// Works without the price list too. Nil when Apple can't be asked, and then a paid plan stays open.
    private func planStatus(of transaction: Transaction?) async -> Product.SubscriptionInfo.Status? {
        var group = transaction?.subscriptionGroupID ?? product?.subscription?.subscriptionGroupID
        // The last purchase knows it as well, so Settings can explain a refused card also when the price list doesn't load.
        if group == nil { group = await Transaction.latest(for: Self.productID)?.unsafePayloadValue.subscriptionGroupID }
        guard let group else { return nil }
        let statuses = (try? await Product.SubscriptionInfo.status(for: group)) ?? []
        return statuses.first { (try? $0.transaction.payloadValue.productID) == Self.productID }
    }

    private func currentPlan(_ transaction: Transaction?, _ status: Product.SubscriptionInfo.Status?) -> Plan {
        switch status?.state {
        case .inGracePeriod?: return .paymentProblem(stillOpen: true)
        case .inBillingRetryPeriod?: return .paymentProblem(stillOpen: false)
        default: break
        }
        guard let transaction else { return .none }
        if let status, case .verified(let renewal) = status.renewalInfo, !renewal.willAutoRenew { return .ends(transaction.expirationDate) }
        return .renews(transaction.expirationDate)
    }

    func buy(_ product: Product) async -> Outcome {
        do {
            var result = try await product.purchase()
            // After a plan has ended, iOS 27 can answer with the old month, and then nothing new was bought. Put that one away and ask again.
            if let old = Self.endedMonth(in: result) {
                await old.finish()
                result = try await product.purchase()
            }
            guard Self.endedMonth(in: result) == nil else { return .failed(Self.didNotGoThrough) }
            switch result {
            case .success(.verified(let transaction)):
                // Apple has confirmed it, so the cameras open now. The details may take a moment longer.
                newestAnswer = looksStarted
                isPaid = true
                paidUntil = transaction.expirationDate
                await transaction.finish()
                await answer(within: .seconds(5)) { await self.refresh() }
                return .bought
            case .success(.unverified):
                return .failed(String(localized: "Apple couldn’t confirm this purchase. The cameras are not open yet. Try Restore in a minute."))
            case .userCancelled: return .cancelled
            case .pending: return .waiting
            @unknown default: return .cancelled
            }
        } catch { return .failed(Self.didNotGoThrough) }
    }

    private static var didNotGoThrough: String { String(localized: "The purchase didn’t go through. Try again in a moment.") }

    private static func endedMonth(in result: Product.PurchaseResult) -> Transaction? {
        guard case .success(.verified(let transaction)) = result, let end = transaction.expirationDate, end <= .now else { return nil }
        return transaction
    }

    /// Returns true when a running plan was found.
    func restore() async -> Bool {
        try? await AppStore.sync()
        await refresh()
        return isPaid
    }
}
