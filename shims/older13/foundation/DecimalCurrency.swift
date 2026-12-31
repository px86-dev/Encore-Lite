// Foundation seam: iOS 15's Decimal format styles, built on iOS 13's NumberFormatter.
import Foundation

extension Decimal {
    public struct FormatStyle: Codable, Hashable, Sendable {
        public struct Currency: Codable, Hashable, Sendable {
            public var locale: Locale
            public var currencyCode: String

            public init(code: String, locale: Locale = .autoupdatingCurrent) {
                self.currencyCode = code
                self.locale = locale
            }

            public func format(_ value: Decimal) -> String {
                let formatter = NumberFormatter()
                formatter.locale = locale
                formatter.numberStyle = .currency
                formatter.currencyCode = currencyCode
                return formatter.string(from: NSDecimalNumber(decimal: value)) ?? ""
            }

            public func locale(_ locale: Locale) -> Decimal.Encore13::FormatStyle.Currency {
                var copy = self
                copy.locale = locale
                return copy
            }
        }

        public var locale: Locale
        internal var _options: _EncoreNumberOptions = _EncoreNumberOptions()

        public init(locale: Locale = .autoupdatingCurrent) {
            self.locale = locale
        }

        public func grouping(_ group: NumberFormatStyleConfiguration.Grouping) -> Decimal.Encore13::FormatStyle {
            var copy = self
            copy._options.grouping = group
            return copy
        }

        public func precision(_ p: NumberFormatStyleConfiguration.Precision) -> Decimal.Encore13::FormatStyle {
            var copy = self
            copy._options.precision = p
            return copy
        }

        public func sign(strategy: NumberFormatStyleConfiguration.SignDisplayStrategy) -> Decimal.Encore13::FormatStyle {
            var copy = self
            copy._options.sign = strategy
            return copy
        }

        public func decimalSeparator(strategy: NumberFormatStyleConfiguration.DecimalSeparatorDisplayStrategy) -> Decimal.Encore13::FormatStyle {
            var copy = self
            copy._options.decimalSeparator = strategy
            return copy
        }

        public func rounded(rule: NumberFormatStyleConfiguration.RoundingRule = .toNearestOrEven, increment: Int? = nil) -> Decimal.Encore13::FormatStyle {
            var copy = self
            copy._options.roundingRule = _EncoreRoundingRule(rule)
            copy._options.roundingIncrement = increment.map(Double.init)
            return copy
        }

        public func scale(_ multiplicand: Double) -> Decimal.Encore13::FormatStyle {
            var copy = self
            copy._options.scale = multiplicand
            return copy
        }

        public func notation(_ notation: NumberFormatStyleConfiguration.Notation) -> Decimal.Encore13::FormatStyle {
            var copy = self
            copy._options.notation = notation
            return copy
        }

        public func format(_ value: Decimal) -> String {
            _encoreFormatNumber(NSDecimalNumber(decimal: value), locale: locale, options: _options, numberStyle: .decimal, defaultFractionDigits: 38)
        }

        public func locale(_ locale: Locale) -> Decimal.Encore13::FormatStyle {
            var copy = self
            copy.locale = locale
            return copy
        }
    }
}

extension Decimal.Encore13::FormatStyle: FormatStyle {
    public typealias FormatInput = Decimal
    public typealias FormatOutput = String
}

extension Decimal.Encore13::FormatStyle.Currency: FormatStyle {
    public typealias FormatInput = Decimal
    public typealias FormatOutput = String
}

extension FormatStyle where Self == Decimal.Encore13::FormatStyle {
    public static var number: Decimal.Encore13::FormatStyle {
        Decimal.Encore13::FormatStyle()
    }
}

extension FormatStyle where Self == Decimal.Encore13::FormatStyle.Currency {
    public static func currency(code: String) -> Self {
        Decimal.Encore13::FormatStyle.Currency(code: code)
    }
}

extension Decimal {
    public func formatted() -> String {
        Decimal.Encore13::FormatStyle().format(self)
    }

    public func formatted<F: _EncoreFormatStyle>(_ format: F) -> F.FormatOutput where F.FormatInput == Decimal {
        format.format(self)
    }
}
