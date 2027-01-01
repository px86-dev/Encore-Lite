// Where a purchase was made (iOS 16's StoreKit), for iOS 15, whose transactions say it in their JSON.
import Foundation
import StoreKit

extension AppStore {
    public struct Environment: RawRepresentable, Hashable, Sendable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public static let production = Self(rawValue: "Production")
        public static let sandbox = Self(rawValue: "Sandbox")
        public static let xcode = Self(rawValue: "Xcode")
        init(json: Data) {
            let object = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any]
            self.init(rawValue: object?["environment"] as? String ?? "Production")
        }
    }
}
extension VerificationResult.VerificationError { public var errorDescription: String? { "The App Store's signature could not be verified (\(self))." } }       // iOS 15.4
extension Transaction { public var environment: AppStore.EncoreStoreKit15::Environment { .init(json: jsonRepresentation) } }
extension Product.SubscriptionInfo.RenewalInfo {
    public var environment: AppStore.EncoreStoreKit15::Environment { .init(json: jsonRepresentation) }
    public var recentSubscriptionStartDate: Date {
        let object = (try? JSONSerialization.jsonObject(with: jsonRepresentation)) as? [String: Any]
        return (object?["recentSubscriptionStartDate"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) } ?? .distantPast
    }
}
extension Product.SubscriptionPeriod {
    private func ends(_ date: Date) -> Date {
        let calendar = Calendar(identifier: .gregorian)
        let part: Calendar.Component
        switch unit {
        case .day: part = .day
        case .week: part = .weekOfYear
        case .month: part = .month
        case .year: part = .year
        @unknown default: part = .day
        }
        return calendar.date(byAdding: part, value: value, to: date) ?? date
    }
    public func dateRange(referenceDate: Date = Date()) -> Range<Date> { referenceDate ..< max(ends(referenceDate), referenceDate) }
    public func formatted<S: FormatStyle>(_ format: S, referenceDate: Date = Date()) -> S.FormatOutput where S.FormatInput == Range<Date> { format.format(dateRange(referenceDate: referenceDate)) }
}
