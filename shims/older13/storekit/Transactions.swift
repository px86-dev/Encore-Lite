// StoreKit 2 transactions on iOS 13.1. SKPaymentQueue only reports pending
// purchased/restored transactions and never signed JWS data, so every
// observed transaction is unverified and expressions of entitlement/history
// are intentionally left unmatched.
import Foundation
import StoreKit

fileprivate enum EncoreStore13TransactionSource: Sendable {
    case updates
    case unfinished
    case empty
}

@frozen public enum VerificationResult<SignedType> {
    public enum VerificationError: Error, Equatable, Hashable, Sendable {
        case revokedCertificate
        case invalidCertificateChain
        case invalidDeviceVerification
        case invalidEncoding
        case invalidSignature
        case missingRequiredProperties
    }

    case unverified(SignedType, VerificationError)
    case verified(SignedType)

    public var payloadValue: SignedType {
        get throws {
            switch self {
            case .unverified(_, let error):
                throw error
            case .verified(let payload):
                return payload
            }
        }
    }

    public var unsafePayloadValue: SignedType {
        switch self {
        case .unverified(let payload, _), .verified(let payload):
            return payload
        }
    }
}

extension EncoreStore13::VerificationResult: Equatable where SignedType: Equatable {
    public static func == (lhs: EncoreStore13::VerificationResult<SignedType>,
                           rhs: EncoreStore13::VerificationResult<SignedType>) -> Bool {
        switch (lhs, rhs) {
        case let (.verified(a), .verified(b)):
            return a == b
        case let (.unverified(a, ae), .unverified(b, be)):
            return a == b && ae == be
        default:
            return false
        }
    }
}

extension EncoreStore13::VerificationResult: Hashable where SignedType: Hashable {
    public func hash(into hasher: inout Hasher) {
        switch self {
        case .verified(let payload):
            hasher.combine(false)
            hasher.combine(payload)
        case .unverified(let payload, let error):
            hasher.combine(true)
            hasher.combine(payload)
            hasher.combine(error)
        }
    }
}

extension EncoreStore13::VerificationResult: Sendable where SignedType: Sendable {}

public struct Transaction: Equatable, Hashable, Sendable {
    public struct OfferType: RawRepresentable, Hashable, Sendable {
        public let rawValue: Int

        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        public static let introductory = OfferType(rawValue: 1)
        public static let promotional = OfferType(rawValue: 2)
        public static let code = OfferType(rawValue: 3)
        public static var winBack: OfferType { OfferType(rawValue: 4) }

        public typealias RawValue = Int
    }

    public struct OwnershipType: RawRepresentable, Hashable, Sendable {
        public let rawValue: String

        public init(rawValue: String) {
            self.rawValue = rawValue
        }

        public static let purchased = OwnershipType(rawValue: "PURCHASED")
        public static let familyShared = OwnershipType(rawValue: "FAMILY_SHARED")

        public typealias RawValue = String
    }

    public let id: UInt64
    public let originalID: UInt64
    public let productID: String
    public let purchaseDate: Date
    public let originalPurchaseDate: Date
    public let purchasedQuantity: Int

    public var offerID: String? { nil }
    public var offerType: OfferType? { nil }
    public var subscriptionGroupID: String? { nil }
    public var isUpgraded: Bool { false }
    public var productType: EncoreStore13::Product.ProductType { .unknown }
    public var ownershipType: OwnershipType { .purchased }
    public var expirationDate: Date? { nil }
    public var revocationDate: Date? { nil }
    public var appAccountToken: UUID? { nil }

    public static func == (lhs: EncoreStore13::Transaction,
                           rhs: EncoreStore13::Transaction) -> Bool {
        lhs.id == rhs.id
            && lhs.originalID == rhs.originalID
            && lhs.productID == rhs.productID
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    internal init?(_ transaction: SKPaymentTransaction) {
        switch transaction.transactionState {
        case .purchased, .restored:
            break
        case .purchasing, .failed, .deferred:
            return nil
        @unknown default:
            return nil
        }
        guard let identifier = transaction.transactionIdentifier,
              let id = UInt64(identifier) else {
            return nil
        }
        let originalID: UInt64
        if let original = transaction.original {
            guard let originalIdentifier = original.transactionIdentifier,
                  let parsedOriginalID = UInt64(originalIdentifier) else {
                return nil
            }
            originalID = parsedOriginalID
        } else {
            originalID = id
        }
        let rawPurchaseDate: Date? = transaction.transactionDate
        let rawOriginalDate: Date? = transaction.original?.transactionDate
        let purchaseDate = rawPurchaseDate ?? rawOriginalDate ?? Date(timeIntervalSince1970: 0)
        self.id = id
        self.originalID = originalID
        self.productID = transaction.payment.productIdentifier
        self.purchaseDate = purchaseDate
        self.originalPurchaseDate = rawOriginalDate ?? purchaseDate
        self.purchasedQuantity = max(1, transaction.payment.quantity)
    }

    public struct Transactions: AsyncSequence, Sendable {
        public typealias Element = EncoreStore13::VerificationResult<EncoreStore13::Transaction>

        public struct AsyncIterator: AsyncIteratorProtocol {
            public typealias Element = EncoreStore13::VerificationResult<EncoreStore13::Transaction>

            private var base: AsyncStream<EncoreStore13::VerificationResult<EncoreStore13::Transaction>>.Iterator
            private let registration: EncoreStore13TransactionRegistration

            fileprivate init(
                _ base: AsyncStream<EncoreStore13::VerificationResult<EncoreStore13::Transaction>>.Iterator,
                _ registration: EncoreStore13TransactionRegistration
            ) {
                self.base = base
                self.registration = registration
            }

            public mutating func next() async -> EncoreStore13::VerificationResult<EncoreStore13::Transaction>? {
                await base.next()
            }
        }

        fileprivate let source: EncoreStore13TransactionSource

        fileprivate init(source: EncoreStore13TransactionSource = .updates) {
            self.source = source
        }

        public __consuming func makeAsyncIterator() -> EncoreStore13::Transaction.Transactions.AsyncIterator {
            let registration = EncoreStore13TransactionRegistration()
            let stream: AsyncStream<EncoreStore13::VerificationResult<EncoreStore13::Transaction>>
            switch source {
            case .updates:
                stream = AsyncStream<EncoreStore13::VerificationResult<EncoreStore13::Transaction>> { continuation in
                    continuation.onTermination = { [weak registration] _ in
                        registration?.cancel()
                    }
                    registration.install(continuation)
                }
            case .unfinished:
                let snapshot: [EncoreStore13::VerificationResult<EncoreStore13::Transaction>] =
                    SKPaymentQueue.default().transactions.compactMap { rawTransaction in
                        guard let value = EncoreStore13::Transaction(rawTransaction) else { return nil }
                        return .unverified(value, .missingRequiredProperties)
                    }
                stream = AsyncStream<EncoreStore13::VerificationResult<EncoreStore13::Transaction>> { continuation in
                    for result in snapshot {
                        continuation.yield(result)
                    }
                    continuation.finish()
                }
            case .empty:
                stream = AsyncStream<EncoreStore13::VerificationResult<EncoreStore13::Transaction>> { continuation in
                    continuation.finish()
                }
            }
            return EncoreStore13::Transaction.Transactions.AsyncIterator(stream.makeAsyncIterator(), registration)
        }
    }

    public static var updates: EncoreStore13::Transaction.Transactions {
        EncoreStore13::Transaction.Transactions(source: .updates)
    }

    public static var all: EncoreStore13::Transaction.Transactions {
        EncoreStore13::Transaction.Transactions(source: .empty)
    }

    public static var currentEntitlements: EncoreStore13::Transaction.Transactions {
        EncoreStore13::Transaction.Transactions(source: .empty)
    }

    public static var unfinished: EncoreStore13::Transaction.Transactions {
        EncoreStore13::Transaction.Transactions(source: .unfinished)
    }
}

fileprivate final class EncoreStore13TransactionRegistration: @unchecked Sendable {
    private let lock = NSLock()
    private var observer: EncoreStore13TransactionObserver?
    private var cancelled = false

    func install(
        _ continuation: AsyncStream<EncoreStore13::VerificationResult<EncoreStore13::Transaction>>.Continuation
    ) {
        let observer = EncoreStore13TransactionObserver(continuation: continuation)
        lock.lock()
        if cancelled || self.observer != nil {
            lock.unlock()
            return
        }
        self.observer = observer
        lock.unlock()
        observer.start()
    }

    func cancel() {
        lock.lock()
        if cancelled {
            lock.unlock()
            return
        }
        cancelled = true
        let observer = self.observer
        self.observer = nil
        lock.unlock()
        observer?.stop()
    }

    deinit {
        cancel()
    }
}

fileprivate final class EncoreStore13TransactionObserver: NSObject, SKPaymentTransactionObserver, @unchecked Sendable {
    private let continuation: AsyncStream<EncoreStore13::VerificationResult<EncoreStore13::Transaction>>.Continuation
    private var queue: SKPaymentQueue?
    private var stopped = false

    init(continuation: AsyncStream<EncoreStore13::VerificationResult<EncoreStore13::Transaction>>.Continuation) {
        self.continuation = continuation
        super.init()
    }

    func start() {
        if Thread.isMainThread {
            startOnMain()
        } else {
            DispatchQueue.main.async {
                self.startOnMain()
            }
        }
    }

    func stop() {
        if Thread.isMainThread {
            stopOnMain()
        } else {
            DispatchQueue.main.async {
                self.stopOnMain()
            }
        }
    }

    private func startOnMain() {
        guard !stopped, queue == nil else { return }
        let queue = SKPaymentQueue.default()
        self.queue = queue
        queue.add(self)
    }

    private func stopOnMain() {
        guard !stopped else { return }
        stopped = true
        guard let queue = queue else { return }
        self.queue = nil
        queue.remove(self)
    }

    func paymentQueue(
        _ queue: SKPaymentQueue,
        updatedTransactions transactions: [SKPaymentTransaction]
    ) {
        for transaction in transactions {
            switch transaction.transactionState {
            case .purchased, .restored:
                guard let value = EncoreStore13::Transaction(transaction) else { continue }
                let result: EncoreStore13::VerificationResult<EncoreStore13::Transaction> =
                    .unverified(value, .missingRequiredProperties)
                continuation.yield(result)
            case .purchasing, .failed, .deferred:
                break
            @unknown default:
                break
            }
        }
    }
}
