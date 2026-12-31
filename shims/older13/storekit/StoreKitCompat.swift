// StoreKit 2 API surface that StoreKit 1 on iOS 13 cannot back directly.
// Everything here is either an honest observation of StoreKit 1 state or an
// explicit unavailable fallback: no verified transactions, entitlements,
// charges, or signed JWS data are ever fabricated.
import Foundation
import StoreKit
import UIKit
import _Concurrency

public enum StoreKitError: Error, LocalizedError {
    case unknown
    case userCancelled
    case networkError(URLError)
    case systemError(Error)
    case notAvailableInStorefront

    public var errorDescription: String? {
        switch self {
        case .unknown:
            return "The operation is unavailable with StoreKit 1 on iOS 13."
        case .userCancelled:
            return "The user cancelled the operation."
        case .networkError(let error):
            return error.localizedDescription
        case .systemError(let error):
            return error.localizedDescription
        case .notAvailableInStorefront:
            return "The operation is not available in the current storefront."
        }
    }
}

public struct InvalidRequestError: Error, Sendable {
    public init() {}
}

extension EncoreStore13::AppStore {
    public static var canMakePayments: Bool {
        SKPaymentQueue.canMakePayments()
    }
}

// MARK: - BackingValue

public enum BackingValue {
    case string(String)
    case number(Double)
    case bigInt(Int64)
    case bool(Bool)
    case array([BackingValue])
    case dictionary([String: BackingValue])
    case `nil`

    public subscript(key: String) -> BackingValue {
        get {
            if case .dictionary(let dictionary) = self {
                if let value = dictionary[key] { return value }
            }
            return .nil
        }
        set {
            switch self {
            case .dictionary(var dictionary):
                dictionary[key] = newValue
                self = .dictionary(dictionary)
            case .nil:
                self = .dictionary([key: newValue])
            default:
                break
            }
        }
    }
}

extension String {
    public init?(_ value: EncoreStore13::BackingValue) {
        switch value {
        case .string(let string):
            self = string
        case .number(let number):
            self = String(number)
        case .bigInt(let integer):
            self = String(integer)
        case .bool(let boolean):
            self = String(boolean)
        default:
            return nil
        }
    }
}

extension Decimal {
    public init?(_ value: EncoreStore13::BackingValue) {
        switch value {
        case .number(let number):
            self = Decimal(number)
        case .bigInt(let integer):
            self = Decimal(Int(integer))
        case .string(let string):
            guard let decimal = Decimal(string: string) else { return nil }
            self = decimal
        default:
            return nil
        }
    }
}

extension EncoreStore13::Product {
    public var backing: EncoreStore13::BackingValue {
        .dictionary([
            "attributes": .dictionary([
                "icuLocale": .string(skProduct.priceLocale.identifier)
            ])
        ])
    }
}

extension EncoreStore13::Transaction {
    public var backing: EncoreStore13::BackingValue {
        let purchaseMillis = Int64((purchaseDate.timeIntervalSince1970 * 1000).rounded())
        let originalMillis = Int64((originalPurchaseDate.timeIntervalSince1970 * 1000).rounded())
        return .dictionary([
            "transactionId": .bigInt(Int64(bitPattern: id)),
            "originalTransactionId": .bigInt(Int64(bitPattern: originalID)),
            "productId": .string(productID),
            "purchaseDate": .bigInt(purchaseMillis),
            "originalPurchaseDate": .bigInt(originalMillis),
            "quantity": .bigInt(Int64(purchasedQuantity)),
            "ownershipType": .string(ownershipType.rawValue),
            "transactionReason": .string("PURCHASE")
        ])
    }
}

// MARK: - Storefront updates

extension EncoreStore13::Storefront {
    public struct Storefronts: AsyncSequence, Sendable {
        public typealias Element = EncoreStore13::Storefront

        public struct AsyncIterator: AsyncIteratorProtocol {
            public typealias Element = EncoreStore13::Storefront

            public mutating func next() async -> EncoreStore13::Storefront? {
                nil
            }
        }

        public func makeAsyncIterator() -> EncoreStore13::Storefront.Storefronts.AsyncIterator {
            EncoreStore13::Storefront.Storefronts.AsyncIterator()
        }
    }

    // StoreKit 1 has no storefront change stream here; an empty sequence is safer
    // than synthesizing change notifications.
    public static var updates: EncoreStore13::Storefront.Storefronts {
        EncoreStore13::Storefront.Storefronts()
    }
}

// MARK: - Transactions

extension EncoreStore13::Transaction {
    public enum RefundRequestStatus: Equatable, Hashable, Sendable {
        case success
        case userCancelled
    }

    public static func currentEntitlement(
        for productID: String
    ) async -> EncoreStore13::VerificationResult<EncoreStore13::Transaction>? {
        _ = productID
        return nil
    }

    @MainActor
    public static func beginRefundRequest(
        for transactionID: UInt64,
        in scene: UIWindowScene
    ) async throws -> EncoreStore13::Transaction.RefundRequestStatus {
        _ = transactionID
        _ = scene
        throw EncoreStore13::StoreKitError.unknown
    }

    /// Finishes a StoreKit 1 transaction only when the same transaction is still
    /// present in `SKPaymentQueue.default().transactions`.
    public func finish() async {
        let transactionID = id
        if Thread.isMainThread {
            encoreFinishLegacyTransaction(transactionID)
        } else {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                DispatchQueue.main.async {
                    encoreFinishLegacyTransaction(transactionID)
                    continuation.resume()
                }
            }
        }
    }
}

private func encoreFinishLegacyTransaction(_ id: UInt64) {
    let queue = SKPaymentQueue.default()
    for transaction in queue.transactions {
        guard let identifier = transaction.transactionIdentifier,
              UInt64(identifier) == id else { continue }
        switch transaction.transactionState {
        case .purchased, .restored:
            queue.finishTransaction(transaction)
            return
        case .purchasing, .failed, .deferred:
            continue
        @unknown default:
            continue
        }
    }
}

// StoreKit 1 never produces signed JWS representations.
extension EncoreStore13::VerificationResult where SignedType == EncoreStore13::Transaction {
    public var jwsRepresentation: String { "" }
}

extension EncoreStore13::VerificationResult where SignedType == EncoreStore13::Product.SubscriptionInfo.RenewalInfo {
    public var jwsRepresentation: String { "" }
}

// MARK: - Subscription info

extension EncoreStore13::Product.SubscriptionInfo {
    public struct RenewalInfo: Equatable, Hashable, Sendable {
        public let signedDate: Date
        public let willAutoRenew: Bool

        internal init(
            signedDate: Date = Date(timeIntervalSince1970: 0),
            willAutoRenew: Bool = false
        ) {
            self.signedDate = signedDate
            self.willAutoRenew = willAutoRenew
        }
    }

    public struct Status: Equatable, Hashable, Sendable {
        public let transaction: EncoreStore13::VerificationResult<EncoreStore13::Transaction>
        public let renewalInfo: EncoreStore13::VerificationResult<EncoreStore13::Product.SubscriptionInfo.RenewalInfo>

        internal init(
            transaction: EncoreStore13::VerificationResult<EncoreStore13::Transaction>,
            renewalInfo: EncoreStore13::VerificationResult<EncoreStore13::Product.SubscriptionInfo.RenewalInfo>
        ) {
            self.transaction = transaction
            self.renewalInfo = renewalInfo
        }
    }

    public static func isEligibleForIntroOffer(for groupID: String) async -> Bool {
        _ = groupID
        return false
    }

    public static func status(
        for groupID: String
    ) async throws -> [EncoreStore13::Product.SubscriptionInfo.Status] {
        _ = groupID
        throw EncoreStore13::StoreKitError.unknown
    }
}

extension EncoreStore13::Product.SubscriptionInfo.Status {
    public struct Statuses: AsyncSequence, Sendable {
        public typealias Element = EncoreStore13::Product.SubscriptionInfo.Status

        public struct AsyncIterator: AsyncIteratorProtocol {
            public typealias Element = EncoreStore13::Product.SubscriptionInfo.Status

            public mutating func next() async -> EncoreStore13::Product.SubscriptionInfo.Status? {
                nil
            }
        }

        public func makeAsyncIterator() -> EncoreStore13::Product.SubscriptionInfo.Status.Statuses.AsyncIterator {
            EncoreStore13::Product.SubscriptionInfo.Status.Statuses.AsyncIterator()
        }
    }

    public static var updates: EncoreStore13::Product.SubscriptionInfo.Status.Statuses {
        EncoreStore13::Product.SubscriptionInfo.Status.Statuses()
    }
}
