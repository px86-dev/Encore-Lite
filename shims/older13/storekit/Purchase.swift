// StoreKit 2 purchases and App Store management for iOS 13, built on StoreKit 1.
import Foundation
import StoreKit
import UIKit

/// StoreKit 2's `AppStore`, with what StoreKit 1 can provide on iOS 13.
public enum AppStore {
    /// StoreKit 2's `sync()` is limited here to StoreKit 1's restore operation.
    /// It waits for `restoreCompletedTransactions` to finish or fail, but it does
    /// not finish transactions or grant entitlements; the app's own payment queue
    /// observer must process and finish any restored transactions.
    public static func sync() async throws {
        let queue = SKPaymentQueue.default()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let observer = EncoreRestoreObserver(queue: queue, continuation: continuation)
            queue.add(observer)
            queue.restoreCompletedTransactions()
        }
    }

    /// StoreKit 2's subscription management screen, opened through the App Store URL.
    @MainActor
    public static func showManageSubscriptions(in scene: UIWindowScene) async throws {
        _ = scene
        guard let url = URL(string: "https://apps.apple.com/account/subscriptions") else {
            throw EncoreLegacyStoreKitError.manageSubscriptionsUnavailable
        }
        let opened = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            UIApplication.shared.open(url, options: [:]) { success in
                continuation.resume(returning: success)
            }
        }
        guard opened else {
            throw EncoreLegacyStoreKitError.manageSubscriptionsUnavailable
        }
    }
}

/// Explicit app configuration for StoreKit 2 purchases on iOS 13.
/// StoreKit 1 cannot start a purchase without charging or fabricate a verified
/// transaction, so there is no default handler and `Product.purchase` fails
/// before any charge when this is nil.
public enum EncoreLegacyStoreKit {
    public typealias PurchaseHandler = (SKProduct, Int) async throws -> SKPaymentTransaction

    private final class Storage: @unchecked Sendable {
        private let lock = NSLock()
        private var handler: PurchaseHandler?

        func get() -> PurchaseHandler? {
            lock.lock()
            defer { lock.unlock() }
            return handler
        }

        func set(_ newValue: PurchaseHandler?) {
            lock.lock()
            handler = newValue
            lock.unlock()
        }
    }

    private static let storage = Storage()

    public static var purchaseHandler: PurchaseHandler? {
        get { storage.get() }
        set { storage.set(newValue) }
    }
}

public enum EncoreLegacyStoreKitError: Error, LocalizedError, CustomStringConvertible {
    case purchaseHandlerUnavailable
    case unsupportedPurchaseOption(String)
    case duplicatePurchaseOption(String)
    case productIdentifierMismatch(expected: String, actual: String?)
    case unmappableTransaction
    case incompleteTransaction
    case transactionFailedWithoutError
    case unsupportedTransactionState(Int)
    case manageSubscriptionsUnavailable

    public var errorDescription: String? {
        switch self {
        case .purchaseHandlerUnavailable:
            return "StoreKit 2 purchase is unsupported on iOS 13 without an app-provided legacy purchase handler (EncoreLegacyStoreKit.purchaseHandler)."
        case .unsupportedPurchaseOption(let name):
            return "StoreKit 2 purchase option '\(name)' is unsupported on iOS 13's StoreKit 1 adapter."
        case .duplicatePurchaseOption(let name):
            return "Duplicate StoreKit 2 purchase option '\(name)' is unsupported on iOS 13's StoreKit 1 adapter."
        case .productIdentifierMismatch(let expected, let actual):
            return "The legacy transaction is for product '\(actual ?? "nil")', not '\(expected)'."
        case .unmappableTransaction:
            return "The legacy transaction could not be converted into a StoreKit 2 transaction."
        case .incompleteTransaction:
            return "The legacy purchase handler returned a transaction that is still in progress."
        case .transactionFailedWithoutError:
            return "The legacy purchase failed without an error."
        case .unsupportedTransactionState(let state):
            return "The legacy transaction state \(state) is unsupported by StoreKit 2 purchase."
        case .manageSubscriptionsUnavailable:
            return "Could not open the App Store subscription management page."
        }
    }

    public var description: String { errorDescription ?? "StoreKit 1 compatibility error" }
}

private final class EncoreRestoreObserver: NSObject, SKPaymentTransactionObserver {
    private let queue: SKPaymentQueue
    private let continuation: CheckedContinuation<Void, Error>
    private let lock = NSLock()
    private var finished = false

    init(queue: SKPaymentQueue, continuation: CheckedContinuation<Void, Error>) {
        self.queue = queue
        self.continuation = continuation
        super.init()
    }

    func paymentQueue(_ queue: SKPaymentQueue, updatedTransactions transactions: [SKPaymentTransaction]) {
        // Restored transactions are left untouched for the app to verify and finish.
    }

    func paymentQueueRestoreCompletedTransactionsFinished(_ queue: SKPaymentQueue) {
        complete(.success(()))
    }

    func paymentQueue(_ queue: SKPaymentQueue, restoreCompletedTransactionsFailedWithError error: Error) {
        complete(.failure(error))
    }

    private func complete(_ result: Result<Void, Error>) {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        finished = true
        lock.unlock()
        queue.remove(self)
        continuation.resume(with: result)
    }
}

extension EncoreStore13::Product {
    public struct PurchaseOption: Equatable, Hashable, Sendable {
        internal enum Kind: Equatable, Hashable, Sendable {
            case quantity(Int)
            case custom(key: String, value: String)
            case appAccountToken(UUID)
            case promotionalOffer(offerID: String, keyID: String, nonce: UUID, signature: Data, timestamp: Int)
        }

        internal let kind: Kind

        internal init(kind: Kind) {
            self.kind = kind
        }

        public static func quantity(_ quantity: Int) -> EncoreStore13::Product.PurchaseOption {
            EncoreStore13::Product.PurchaseOption(kind: .quantity(quantity))
        }

        public static func custom(key: String, value: String) -> EncoreStore13::Product.PurchaseOption {
            EncoreStore13::Product.PurchaseOption(kind: .custom(key: key, value: value))
        }

        public static func appAccountToken(_ token: UUID) -> EncoreStore13::Product.PurchaseOption {
            EncoreStore13::Product.PurchaseOption(kind: .appAccountToken(token))
        }

        public static func promotionalOffer(
            offerID: String,
            keyID: String,
            nonce: UUID,
            signature: Data,
            timestamp: Int
        ) -> EncoreStore13::Product.PurchaseOption {
            EncoreStore13::Product.PurchaseOption(
                kind: .promotionalOffer(
                    offerID: offerID,
                    keyID: keyID,
                    nonce: nonce,
                    signature: signature,
                    timestamp: timestamp
                )
            )
        }
    }

    public enum PurchaseResult: Sendable {
        case success(EncoreStore13::VerificationResult<EncoreStore13::Transaction>)
        case userCancelled
        case pending
    }

    public enum PurchaseError: Error, LocalizedError, Equatable, Hashable {
        case invalidQuantity
        case productUnavailable
        case purchaseNotAllowed
        case ineligibleForOffer
        case invalidOfferIdentifier
        case invalidOfferPrice
        case invalidOfferSignature
        case missingOfferParameters

        public var errorDescription: String? {
            switch self {
            case .invalidQuantity:
                return "The purchase quantity must be between 1 and 10."
            case .productUnavailable:
                return "The product is unavailable."
            case .purchaseNotAllowed:
                return "The user is not allowed to make purchases."
            case .ineligibleForOffer:
                return "The user is not eligible for the offer."
            case .invalidOfferIdentifier:
                return "The offer identifier is invalid."
            case .invalidOfferPrice:
                return "The offer price is invalid."
            case .invalidOfferSignature:
                return "The offer signature is invalid."
            case .missingOfferParameters:
                return "The offer parameters are missing."
            }
        }
    }
}

extension EncoreStore13::Product {
    /// Runs a purchase only through the app-provided legacy handler. StoreKit 1
    /// cannot supply a verified transaction, so a successful result is always
    /// `.unverified(..., .missingRequiredProperties)`; this method never finishes
    /// transactions, grants entitlements or initiates a payment itself.
    @MainActor
    public func purchase(options: Set<EncoreStore13::Product.PurchaseOption> = []) async throws -> EncoreStore13::Product.PurchaseResult {
        let quantity = try encoreLegacyQuantity(from: options)
        guard let handler = EncoreLegacyStoreKit.purchaseHandler else {
            throw EncoreLegacyStoreKitError.purchaseHandlerUnavailable
        }
        let product = skProduct
        let transaction = try await handler(product, quantity)
        return try encoreLegacyPurchaseResult(transaction, productID: product.productIdentifier)
    }
}

private func encoreLegacyQuantity(from options: Set<EncoreStore13::Product.PurchaseOption>) throws -> Int {
    var quantities: [Int] = []
    var customKeys: [String] = []
    for option in options {
        switch option.kind {
        case .quantity(let quantity):
            quantities.append(quantity)
        case .custom(let key, _):
            customKeys.append(key)
        case .appAccountToken:
            throw EncoreLegacyStoreKitError.unsupportedPurchaseOption("appAccountToken")
        case .promotionalOffer(let offerID, _, _, _, _):
            throw EncoreLegacyStoreKitError.unsupportedPurchaseOption("promotionalOffer(\(offerID))")
        }
    }
    if customKeys.count != Set(customKeys).count {
        throw EncoreLegacyStoreKitError.duplicatePurchaseOption("custom")
    }
    if let key = customKeys.first {
        throw EncoreLegacyStoreKitError.unsupportedPurchaseOption("custom(\(key))")
    }
    guard quantities.count <= 1 else {
        throw EncoreLegacyStoreKitError.duplicatePurchaseOption("quantity")
    }
    let quantity = quantities.first ?? 1
    guard (1...10).contains(quantity) else {
        throw EncoreStore13::Product.PurchaseError.invalidQuantity
    }
    return quantity
}

private func encoreLegacyPurchaseResult(_ transaction: SKPaymentTransaction, productID: String) throws -> EncoreStore13::Product.PurchaseResult {
    let returnedID = transaction.payment.productIdentifier
    guard returnedID == productID else {
        throw EncoreLegacyStoreKitError.productIdentifierMismatch(expected: productID, actual: returnedID)
    }
    switch transaction.transactionState {
    case .purchased:
        guard let mapped = EncoreStore13::Transaction(transaction) else {
            throw EncoreLegacyStoreKitError.unmappableTransaction
        }
        let verification = EncoreStore13::VerificationResult<EncoreStore13::Transaction>.unverified(mapped, .missingRequiredProperties)
        return .success(verification)
    case .deferred:
        return .pending
    case .failed:
        if let error = transaction.error {
            let nsError = error as NSError
            if nsError.domain == SKErrorDomain && nsError.code == SKError.Code.paymentCancelled.rawValue {
                return .userCancelled
            }
            throw error
        }
        throw EncoreLegacyStoreKitError.transactionFailedWithoutError
    case .purchasing:
        throw EncoreLegacyStoreKitError.incompleteTransaction
    case .restored:
        throw EncoreLegacyStoreKitError.unsupportedTransactionState(transaction.transactionState.rawValue)
    @unknown default:
        throw EncoreLegacyStoreKitError.unsupportedTransactionState(transaction.transactionState.rawValue)
    }
}
