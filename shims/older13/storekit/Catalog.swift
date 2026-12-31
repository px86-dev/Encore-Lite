// StoreKit 2 product catalog and storefront metadata on iOS 13's StoreKit 1.
// Swift 5, module EncoreStore13 (module-abi-name StoreKit), library evolution.
import Foundation
import StoreKit
import _Concurrency

private func encoreCatalogPrice(_ price: NSDecimalNumber, locale: Locale) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .currency
    formatter.locale = locale
    return formatter.string(from: price) ?? price.stringValue
}

private final class EncoreCatalogProductsDelegate: NSObject, SKProductsRequestDelegate, @unchecked Sendable {
    private enum Phase {
        case idle
        case running
        case finished
    }

    private let lock = NSLock()
    private var phase: Phase = .idle
    private var cancelled = false
    private var continuation: CheckedContinuation<[EncoreStore13::Product], Error>?
    private var request: SKProductsRequest?

    func start(identifiers: Set<String>, continuation: CheckedContinuation<[EncoreStore13::Product], Error>) {
        lock.lock()
        if cancelled {
            lock.unlock()
            continuation.resume(throwing: CancellationError())
            return
        }
        phase = .running
        self.continuation = continuation
        let request = SKProductsRequest(productIdentifiers: identifiers)
        self.request = request
        request.delegate = self
        lock.unlock()
        request.start()
    }

    func cancel() {
        lock.lock()
        cancelled = true
        guard phase == .running else {
            lock.unlock()
            return
        }
        phase = .finished
        let continuation = self.continuation
        self.continuation = nil
        let request = self.request
        self.request = nil
        lock.unlock()
        request?.cancel()
        continuation?.resume(throwing: CancellationError())
    }

    private func finish(_ result: Result<[EncoreStore13::Product], Error>) {
        lock.lock()
        guard phase == .running else {
            lock.unlock()
            return
        }
        phase = .finished
        let continuation = self.continuation
        self.continuation = nil
        self.request = nil
        lock.unlock()
        continuation?.resume(with: result)
    }

    func productsRequest(_ request: SKProductsRequest, didReceive response: SKProductsResponse) {
        let products = response.products.map { EncoreStore13::Product(skProduct: $0) }
        finish(.success(products))
    }

    func request(_ request: SKRequest, didFailWithError error: Error) {
        finish(.failure(error))
    }
}

public struct Storefront: Identifiable, Sendable {
    public let countryCode: String
    public let id: String

    internal init(countryCode: String, id: String) {
        self.countryCode = countryCode
        self.id = id
    }

    public static var current: EncoreStore13::Storefront? {
        get async {
            guard let storefront = SKPaymentQueue.default().storefront else { return nil }
            return EncoreStore13::Storefront(
                countryCode: storefront.countryCode,
                id: storefront.identifier
            )
        }
    }
}

public struct Product: Hashable, Identifiable, @unchecked Sendable {
    public typealias ID = String

    internal let skProduct: SKProduct

    internal init(skProduct: SKProduct) {
        self.skProduct = skProduct
    }

    public var id: String {
        skProduct.productIdentifier
    }

    public var type: EncoreStore13::Product.ProductType {
        skProduct.subscriptionPeriod != nil
            ? EncoreStore13::Product.ProductType.autoRenewable
            : EncoreStore13::Product.ProductType.unknown
    }

    public var displayName: String {
        skProduct.localizedTitle
    }

    public var description: String {
        skProduct.localizedDescription
    }

    public var price: Decimal {
        skProduct.price.decimalValue
    }

    public var displayPrice: String {
        encoreCatalogPrice(skProduct.price, locale: skProduct.priceLocale)
    }

    public var subscription: EncoreStore13::Product.SubscriptionInfo? {
        guard let period = skProduct.subscriptionPeriod else { return nil }
        return EncoreStore13::Product.SubscriptionInfo(skProduct: skProduct, period: period)
    }

    public static func == (lhs: EncoreStore13::Product, rhs: EncoreStore13::Product) -> Bool {
        lhs.id == rhs.id
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    public static func products<Identifiers>(for identifiers: Identifiers) async throws -> [EncoreStore13::Product]
        where Identifiers : Collection, Identifiers.Element == String {
        let requested = Set(identifiers)
        if requested.isEmpty { return [] }
        let delegate = EncoreCatalogProductsDelegate()
        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[EncoreStore13::Product], Error>) in
                delegate.start(identifiers: requested, continuation: continuation)
            }
        }, onCancel: {
            delegate.cancel()
        })
    }

    public struct ProductType: RawRepresentable, Equatable, Hashable, Sendable {
        public let rawValue: String

        public init(rawValue: String) {
            self.rawValue = rawValue
        }

        public static let consumable = EncoreStore13::Product.ProductType(rawValue: "consumable")
        public static let nonConsumable = EncoreStore13::Product.ProductType(rawValue: "nonConsumable")
        public static let nonRenewable = EncoreStore13::Product.ProductType(rawValue: "nonRenewable")
        public static let autoRenewable = EncoreStore13::Product.ProductType(rawValue: "autoRenewable")
        public static let unknown = EncoreStore13::Product.ProductType(rawValue: "unknown")
    }

    public struct SubscriptionPeriod: Equatable, Hashable, Sendable {
        public enum Unit: Equatable, Hashable, Sendable {
            case day
            case week
            case month
            case year
        }

        public let unit: EncoreStore13::Product.SubscriptionPeriod.Unit
        public let value: Int

        internal init(unit: EncoreStore13::Product.SubscriptionPeriod.Unit, value: Int) {
            self.unit = unit
            self.value = value
        }

        internal init(period: SKProductSubscriptionPeriod) {
            let unit: EncoreStore13::Product.SubscriptionPeriod.Unit
            switch period.unit {
            case .day: unit = .day
            case .week: unit = .week
            case .month: unit = .month
            case .year: unit = .year
            @unknown default: unit = .day
            }
            self.init(unit: unit, value: Int(period.numberOfUnits))
        }
    }

    public struct SubscriptionOffer: Equatable, Hashable, Sendable {
        public struct OfferType: RawRepresentable, Equatable, Hashable, Sendable {
            public let rawValue: String

            public init(rawValue: String) {
                self.rawValue = rawValue
            }

            public static let introductory = EncoreStore13::Product.SubscriptionOffer.OfferType(rawValue: "introductory")
            public static let promotional = EncoreStore13::Product.SubscriptionOffer.OfferType(rawValue: "promotional")
            public static let winBack = EncoreStore13::Product.SubscriptionOffer.OfferType(rawValue: "winBack")
        }

        public struct PaymentMode: RawRepresentable, Equatable, Hashable, Sendable {
            public let rawValue: String

            public init(rawValue: String) {
                self.rawValue = rawValue
            }

            public static let payAsYouGo = EncoreStore13::Product.SubscriptionOffer.PaymentMode(rawValue: "payAsYouGo")
            public static let payUpFront = EncoreStore13::Product.SubscriptionOffer.PaymentMode(rawValue: "payUpFront")
            public static let freeTrial = EncoreStore13::Product.SubscriptionOffer.PaymentMode(rawValue: "freeTrial")
        }

        public let id: String?
        public let type: EncoreStore13::Product.SubscriptionOffer.OfferType
        public let price: Decimal
        public let displayPrice: String
        public let period: EncoreStore13::Product.SubscriptionPeriod
        public let periodCount: Int
        public let paymentMode: EncoreStore13::Product.SubscriptionOffer.PaymentMode

        internal init(discount: SKProductDiscount) {
            let type: EncoreStore13::Product.SubscriptionOffer.OfferType
            switch discount.type {
            case .introductory:
                type = .introductory
            case .subscription:
                type = EncoreStore13::Product.SubscriptionOffer.OfferType(rawValue: "subscription")
            @unknown default:
                type = EncoreStore13::Product.SubscriptionOffer.OfferType(rawValue: "unknown")
            }

            let paymentMode: EncoreStore13::Product.SubscriptionOffer.PaymentMode
            switch discount.paymentMode {
            case .payAsYouGo:
                paymentMode = .payAsYouGo
            case .payUpFront:
                paymentMode = .payUpFront
            case .freeTrial:
                paymentMode = .freeTrial
            @unknown default:
                paymentMode = EncoreStore13::Product.SubscriptionOffer.PaymentMode(rawValue: "unknown")
            }

            self.id = discount.identifier
            self.type = type
            self.price = discount.price.decimalValue
            self.displayPrice = encoreCatalogPrice(discount.price, locale: discount.priceLocale)
            self.period = EncoreStore13::Product.SubscriptionPeriod(period: discount.subscriptionPeriod)
            self.periodCount = Int(discount.numberOfPeriods)
            self.paymentMode = paymentMode
        }
    }

    public struct SubscriptionInfo: Equatable, Hashable, Sendable {
        public let introductoryOffer: EncoreStore13::Product.SubscriptionOffer?
        public let promotionalOffers: [EncoreStore13::Product.SubscriptionOffer]
        public let winBackOffers: [EncoreStore13::Product.SubscriptionOffer]
        public let subscriptionGroupID: String
        public let subscriptionPeriod: EncoreStore13::Product.SubscriptionPeriod

        internal init(skProduct: SKProduct, period: SKProductSubscriptionPeriod) {
            self.introductoryOffer = skProduct.introductoryPrice.map {
                EncoreStore13::Product.SubscriptionOffer(discount: $0)
            }
            self.promotionalOffers = skProduct.discounts
                .filter { $0.type == .subscription }
                .map { EncoreStore13::Product.SubscriptionOffer(discount: $0) }
            self.winBackOffers = []
            self.subscriptionGroupID = skProduct.subscriptionGroupIdentifier ?? ""
            self.subscriptionPeriod = EncoreStore13::Product.SubscriptionPeriod(period: period)
        }
    }
}
