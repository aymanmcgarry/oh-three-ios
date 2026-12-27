@_exported import Foundation

/// A pretend App Store. Tests set what this person has and what Apple says about it.
public final class PretendStore: @unchecked Sendable {
    nonisolated(unsafe) public static var now = PretendStore()
    public var isReachable = true
    public var owned: [VerificationResult<Transaction>] = []
    public var latest: Transaction?
    public var status: [Product.SubscriptionInfo.Status] = []
    public var answers: [Product.PurchaseResult] = []
    public var purchases = 0
    public var finished: [UInt64] = []
    /// How long Apple takes to say what this person has.
    public var delay = Duration.zero
    /// How long the price takes.
    public var priceDelay = Duration.zero
    public var looks = 0
    public let transactionNews = AsyncStream.makeStream(of: VerificationResult<Transaction>.self)
    public let statusNews = AsyncStream.makeStream(of: Product.SubscriptionInfo.Status.self)
    public init() {}
}

public enum VerificationResult<T: Sendable>: Sendable {
    case verified(T), unverified(T)
    public var unsafePayloadValue: T { switch self { case .verified(let value), .unverified(let value): value } }
    public var payloadValue: T { get throws { if case .verified(let value) = self { value } else { throw CocoaError(.coderInvalidValue) } } }
}

public struct Transaction: Sendable {
    public var id: UInt64 = 1
    public var productID = "ohthree.all.monthly"
    public var revocationDate: Date?
    public var expirationDate: Date?
    public var subscriptionGroupID: String? = "group"
    public init(id: UInt64 = 1, productID: String = "ohthree.all.monthly", ends: Date?, revoked: Date? = nil) {
        self.id = id; self.productID = productID; expirationDate = ends; revocationDate = revoked
    }
    public func finish() async { PretendStore.now.finished.append(id) }

    public static var updates: AsyncStream<VerificationResult<Transaction>> { PretendStore.now.transactionNews.stream }
    public static var currentEntitlements: AsyncStream<VerificationResult<Transaction>> {
        let store = PretendStore.now
        store.looks += 1
        let owned = store.owned, delay = store.delay
        return AsyncStream { line in
            Task {
                if delay > .zero { try? await Task.sleep(for: delay) }
                owned.forEach { line.yield($0) }
                line.finish()
            }
        }
    }
    public static func latest(for id: String) async -> VerificationResult<Transaction>? { PretendStore.now.latest.map { .verified($0) } }
}

public struct Product: Sendable {
    public struct SubscriptionInfo: Sendable {
        public struct RenewalState: Equatable, Sendable {
            public let rawValue: Int
            public init(rawValue: Int) { self.rawValue = rawValue }
            public static let subscribed = Self(rawValue: 1), expired = Self(rawValue: 2), inBillingRetryPeriod = Self(rawValue: 3)
            public static let inGracePeriod = Self(rawValue: 4), revoked = Self(rawValue: 5)
        }
        public struct RenewalInfo: Sendable {
            public var willAutoRenew: Bool
            public init(willAutoRenew: Bool) { self.willAutoRenew = willAutoRenew }
        }
        public struct Status: Sendable {
            public var state: RenewalState
            public var transaction: VerificationResult<Transaction>
            public var renewalInfo: VerificationResult<RenewalInfo>
            public init(state: RenewalState, transaction: Transaction, renews: Bool) {
                self.state = state; self.transaction = .verified(transaction); renewalInfo = .verified(.init(willAutoRenew: renews))
            }
            public static var updates: AsyncStream<Status> { PretendStore.now.statusNews.stream }
        }
        public var subscriptionGroupID = "group"
        public static func status(for group: String) async throws -> [Status] { group == "group" ? PretendStore.now.status : [] }
    }
    public enum PurchaseResult: Sendable { case success(VerificationResult<Transaction>), userCancelled, pending }

    public var id: String
    public var subscription: SubscriptionInfo? = SubscriptionInfo()
    public static func products(for ids: [String]) async throws -> [Product] {
        try? await Task.sleep(for: PretendStore.now.priceDelay)
        guard PretendStore.now.isReachable else { throw URLError(.notConnectedToInternet) }
        return ids.map { Product(id: $0) }
    }
    public func purchase() async throws -> PurchaseResult {
        let store = PretendStore.now
        store.purchases += 1
        guard !store.answers.isEmpty else { throw URLError(.notConnectedToInternet) }
        return store.answers.removeFirst()
    }
}

public enum AppStore {
    nonisolated(unsafe) public static var syncs = 0
    public static func sync() async throws { syncs += 1 }
}
