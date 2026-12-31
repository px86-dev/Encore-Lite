// Foundation seam: iOS 15 number/measurement/date styles, markdown, FileHandle and URLSession gaps.
import Foundation
import Darwin
import _Concurrency

// MARK: - Parsing protocols

public protocol ParseStrategy: Codable, Hashable {
    associatedtype ParseInput
    associatedtype ParseOutput
    func parse(_ value: ParseInput) throws -> ParseOutput
}

public protocol ParseableFormatStyle: Encore13::FormatStyle {
    associatedtype Strategy: Encore13::ParseStrategy where Self.FormatInput == Self.Strategy.ParseOutput, Self.FormatOutput == Self.Strategy.ParseInput
    var parseStrategy: Self.Strategy { get }
}

// MARK: - Number formatting

internal enum _EncoreRoundingRule: Int, Codable, Hashable, Sendable {
    case toNearestOrAwayFromZero = 0
    case toNearestOrEven = 1
    case up = 2
    case down = 3
    case towardZero = 4
    case awayFromZero = 5

    init(_ rule: FloatingPointRoundingRule) {
        switch rule {
        case .toNearestOrAwayFromZero: self = .toNearestOrAwayFromZero
        case .toNearestOrEven: self = .toNearestOrEven
        case .up: self = .up
        case .down: self = .down
        case .towardZero: self = .towardZero
        case .awayFromZero: self = .awayFromZero
        @unknown default: self = .toNearestOrEven
        }
    }

    var formatterMode: NumberFormatter.RoundingMode {
        switch self {
        case .toNearestOrAwayFromZero: return .halfUp
        case .toNearestOrEven: return .halfEven
        case .up: return .ceiling
        case .down: return .floor
        case .towardZero: return .down
        case .awayFromZero: return .up
        }
    }
}

internal struct _EncoreNumberOptions: Codable, Hashable, Sendable {
    var grouping: NumberFormatStyleConfiguration.Grouping = .automatic
    var precision: NumberFormatStyleConfiguration.Precision?
    var sign: NumberFormatStyleConfiguration.SignDisplayStrategy = .automatic
    var decimalSeparator: NumberFormatStyleConfiguration.DecimalSeparatorDisplayStrategy = .automatic
    var roundingRule: _EncoreRoundingRule?
    var roundingIncrement: Double?
    var scale: Double?
    var notation: NumberFormatStyleConfiguration.Notation = .automatic
}

// shortcut: .decimalSeparator(.always), .notation(.compactName) and fractional rounding increments are approximated by NumberFormatter on iOS 13; upgrade when ICU number skeletons are usable without _FoundationICU.
internal func _encoreConfigureNumberFormatter(
    _ formatter: NumberFormatter,
    locale: Locale,
    options: _EncoreNumberOptions,
    numberStyle: NumberFormatter.Style,
    defaultFractionDigits: Int
) {
    formatter.locale = locale
    formatter.numberStyle = numberStyle
    formatter.usesGroupingSeparator = options.grouping._encoreRaw != "never"
    formatter.minimumFractionDigits = 0
    formatter.maximumFractionDigits = defaultFractionDigits

    if options.notation._encoreRaw == "scientific" {
        formatter.numberStyle = .scientific
    }

    if let precision = options.precision {
        let values = precision._encoreValues
        let kind = values.first ?? 0
        switch kind {
        case 0:
            formatter.usesSignificantDigits = true
            let lower = max(1, values[1] ?? 1)
            formatter.minimumSignificantDigits = lower
            let upper = values[2] ?? max(defaultFractionDigits, lower)
            formatter.maximumSignificantDigits = max(lower, upper)
        case 1:
            formatter.usesSignificantDigits = false
            let integerLower = values[1] ?? 1
            let integerUpper = values[2]
            let fractionLower = values[3] ?? 0
            let fractionUpper = values[4]
            formatter.minimumIntegerDigits = max(1, integerLower)
            if let integerUpper = integerUpper {
                formatter.maximumIntegerDigits = max(1, integerUpper)
            }
            formatter.minimumFractionDigits = max(0, fractionLower)
            formatter.maximumFractionDigits = max(formatter.minimumFractionDigits, fractionUpper ?? defaultFractionDigits)
        case 2:
            formatter.usesSignificantDigits = false
            let integerLower = values[1] ?? 1
            let integerUpper = values[2]
            formatter.minimumIntegerDigits = max(1, integerLower)
            if let integerUpper = integerUpper {
                formatter.maximumIntegerDigits = max(1, integerUpper)
            }
        case 3:
            formatter.usesSignificantDigits = false
            let fractionLower = values[3] ?? 0
            let fractionUpper = values[4]
            formatter.minimumFractionDigits = max(0, fractionLower)
            formatter.maximumFractionDigits = max(formatter.minimumFractionDigits, fractionUpper ?? defaultFractionDigits)
        default:
            break
        }
    }

    let signRaw = options.sign._encoreRaw
    if signRaw == "never" {
        formatter.negativePrefix = ""
    } else if signRaw == "always" || signRaw == "alwaysExceptZero" {
        formatter.positivePrefix = "+"
    }

    if let rule = options.roundingRule {
        formatter.roundingMode = rule.formatterMode
    }
    if let increment = options.roundingIncrement, increment > 0 {
        formatter.roundingIncrement = NSNumber(value: increment)
    }
    if let scale = options.scale {
        formatter.multiplier = NSNumber(value: scale)
    }
}

internal func _encoreFormatNumber(
    _ number: NSNumber,
    locale: Locale,
    options: _EncoreNumberOptions,
    numberStyle: NumberFormatter.Style,
    defaultFractionDigits: Int
) -> String {
    let formatter = NumberFormatter()
    _encoreConfigureNumberFormatter(formatter, locale: locale, options: options, numberStyle: numberStyle, defaultFractionDigits: defaultFractionDigits)
    var result = formatter.string(from: number) ?? number.stringValue
    if options.sign._encoreRaw == "alwaysExceptZero", number.doubleValue == 0, result.hasPrefix("+") {
        result.removeFirst()
    }
    return result
}

private func _encoreDecimalNumber<Value: BinaryInteger>(_ value: Value) -> NSNumber {
    return NSDecimalNumber(string: String(describing: value))
}

// MARK: - IntegerFormatStyle

public struct IntegerFormatStyle<Value>: Codable, Hashable, Sendable where Value: BinaryInteger {
    public typealias Configuration = NumberFormatStyleConfiguration
    public var locale: Locale
    internal var _options = _EncoreNumberOptions()

    public init(locale: Locale = .autoupdatingCurrent) {
        self.locale = locale
    }

    public func grouping(_ group: NumberFormatStyleConfiguration.Grouping) -> IntegerFormatStyle<Value> {
        var copy = self
        copy._options.grouping = group
        return copy
    }

    public func precision(_ p: NumberFormatStyleConfiguration.Precision) -> IntegerFormatStyle<Value> {
        var copy = self
        copy._options.precision = p
        return copy
    }

    public func sign(strategy: NumberFormatStyleConfiguration.SignDisplayStrategy) -> IntegerFormatStyle<Value> {
        var copy = self
        copy._options.sign = strategy
        return copy
    }

    public func decimalSeparator(strategy: NumberFormatStyleConfiguration.DecimalSeparatorDisplayStrategy) -> IntegerFormatStyle<Value> {
        var copy = self
        copy._options.decimalSeparator = strategy
        return copy
    }

    public func rounded(rule: NumberFormatStyleConfiguration.RoundingRule = .toNearestOrEven, increment: Int? = nil) -> IntegerFormatStyle<Value> {
        var copy = self
        copy._options.roundingRule = _EncoreRoundingRule(rule)
        copy._options.roundingIncrement = increment.map(Double.init)
        return copy
    }

    public func scale(_ multiplicand: Double) -> IntegerFormatStyle<Value> {
        var copy = self
        copy._options.scale = multiplicand
        return copy
    }

    public func notation(_ notation: NumberFormatStyleConfiguration.Notation) -> IntegerFormatStyle<Value> {
        var copy = self
        copy._options.notation = notation
        return copy
    }

    public func format(_ value: Value) -> String {
        _encoreFormatNumber(_encoreDecimalNumber(value), locale: locale, options: _options, numberStyle: .decimal, defaultFractionDigits: 0)
    }

    public func locale(_ locale: Locale) -> IntegerFormatStyle<Value> {
        var copy = self
        copy.locale = locale
        return copy
    }

    public struct Percent: Codable, Hashable, Sendable {
        public typealias Configuration = NumberFormatStyleConfiguration
        public var locale: Locale
        internal var _options = _EncoreNumberOptions()

        public init(locale: Locale = .autoupdatingCurrent) {
            self.locale = locale
        }

        public func grouping(_ group: NumberFormatStyleConfiguration.Grouping) -> Percent {
            var copy = self
            copy._options.grouping = group
            return copy
        }

        public func precision(_ p: NumberFormatStyleConfiguration.Precision) -> Percent {
            var copy = self
            copy._options.precision = p
            return copy
        }

        public func sign(strategy: NumberFormatStyleConfiguration.SignDisplayStrategy) -> Percent {
            var copy = self
            copy._options.sign = strategy
            return copy
        }

        public func decimalSeparator(strategy: NumberFormatStyleConfiguration.DecimalSeparatorDisplayStrategy) -> Percent {
            var copy = self
            copy._options.decimalSeparator = strategy
            return copy
        }

        public func rounded(rule: NumberFormatStyleConfiguration.RoundingRule = .toNearestOrEven, increment: Int? = nil) -> Percent {
            var copy = self
            copy._options.roundingRule = _EncoreRoundingRule(rule)
            copy._options.roundingIncrement = increment.map(Double.init)
            return copy
        }

        public func scale(_ multiplicand: Double) -> Percent {
            var copy = self
            copy._options.scale = multiplicand
            return copy
        }

        public func notation(_ notation: NumberFormatStyleConfiguration.Notation) -> Percent {
            var copy = self
            copy._options.notation = notation
            return copy
        }

        public func format(_ value: Value) -> String {
            let text = String(describing: value)
            let number: NSNumber
            if let decimal = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) {
                number = NSDecimalNumber(decimal: decimal / Decimal(100))
            } else {
                number = NSDecimalNumber(string: text)
            }
            return _encoreFormatNumber(number, locale: locale, options: _options, numberStyle: .percent, defaultFractionDigits: 0)
        }

        public func locale(_ locale: Locale) -> Percent {
            var copy = self
            copy.locale = locale
            return copy
        }
    }
}

extension IntegerFormatStyle: Encore13::FormatStyle {
    public typealias FormatInput = Value
    public typealias FormatOutput = String
}

extension IntegerFormatStyle.Percent: Encore13::FormatStyle {
    public typealias FormatInput = Value
    public typealias FormatOutput = String
}

internal protocol _EncoreIntegerStyleCarrier {
    var locale: Locale { get }
    var _options: _EncoreNumberOptions { get }
    var _isPercent: Bool { get }
}

extension IntegerFormatStyle: _EncoreIntegerStyleCarrier {
    internal var _isPercent: Bool { false }
}

extension IntegerFormatStyle.Percent: _EncoreIntegerStyleCarrier {
    internal var _isPercent: Bool { true }
}

public struct IntegerParseStrategy<Format>: Encore13::ParseStrategy, Codable, Hashable where Format: Encore13::FormatStyle, Format.FormatInput: BinaryInteger {
    public typealias ParseInput = String
    public typealias ParseOutput = Format.FormatInput
    public var formatStyle: Format
    public var lenient: Bool

    public init(format: Format, lenient: Bool = true) {
        self.formatStyle = format
        self.lenient = lenient
    }

    public func parse(_ value: String) throws -> Format.FormatInput {
        let formatter = NumberFormatter()
        if let carrier = formatStyle as? _EncoreIntegerStyleCarrier {
            _encoreConfigureNumberFormatter(formatter, locale: carrier.locale, options: carrier._options, numberStyle: .decimal, defaultFractionDigits: 0)
        } else {
            formatter.locale = Locale.current
            formatter.numberStyle = .decimal
            formatter.maximumFractionDigits = 0
        }
        formatter.isLenient = lenient
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let number = formatter.number(from: trimmed) else {
            throw CocoaError(.formatting)
        }
        let raw = number.stringValue
        let isPercent = (formatStyle as? _EncoreIntegerStyleCarrier)?._isPercent ?? false
        if isPercent, let decimal = Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX")) {
            let text = NSDecimalNumber(decimal: decimal * Decimal(100)).stringValue
            if let signed = Int64(text), let result = Format.FormatInput(exactly: signed) { return result }
            if let unsigned = UInt64(text), let result = Format.FormatInput(exactly: unsigned) { return result }
        } else {
            if let signed = Int64(raw), let result = Format.FormatInput(exactly: signed) { return result }
            if let unsigned = UInt64(raw), let result = Format.FormatInput(exactly: unsigned) { return result }
        }
        throw CocoaError(.formatting)
    }
}

extension IntegerFormatStyle: Encore13::ParseableFormatStyle {
    public typealias Strategy = IntegerParseStrategy<IntegerFormatStyle<Value>>
    public var parseStrategy: Strategy {
        IntegerParseStrategy(format: self)
    }
}

extension IntegerParseStrategy: Sendable where Format: Sendable {}

// MARK: - FloatingPointFormatStyle

public struct FloatingPointFormatStyle<Value>: Codable, Hashable, Sendable where Value: BinaryFloatingPoint {
    public typealias Configuration = NumberFormatStyleConfiguration
    public var locale: Locale
    internal var _options = _EncoreNumberOptions()

    public init(locale: Locale = .autoupdatingCurrent) {
        self.locale = locale
    }

    public func grouping(_ group: NumberFormatStyleConfiguration.Grouping) -> FloatingPointFormatStyle<Value> {
        var copy = self
        copy._options.grouping = group
        return copy
    }

    public func precision(_ p: NumberFormatStyleConfiguration.Precision) -> FloatingPointFormatStyle<Value> {
        var copy = self
        copy._options.precision = p
        return copy
    }

    public func sign(strategy: NumberFormatStyleConfiguration.SignDisplayStrategy) -> FloatingPointFormatStyle<Value> {
        var copy = self
        copy._options.sign = strategy
        return copy
    }

    public func decimalSeparator(strategy: NumberFormatStyleConfiguration.DecimalSeparatorDisplayStrategy) -> FloatingPointFormatStyle<Value> {
        var copy = self
        copy._options.decimalSeparator = strategy
        return copy
    }

    public func rounded(rule: NumberFormatStyleConfiguration.RoundingRule = .toNearestOrEven, increment: Double? = nil) -> FloatingPointFormatStyle<Value> {
        var copy = self
        copy._options.roundingRule = _EncoreRoundingRule(rule)
        copy._options.roundingIncrement = increment
        return copy
    }

    public func scale(_ multiplicand: Double) -> FloatingPointFormatStyle<Value> {
        var copy = self
        copy._options.scale = multiplicand
        return copy
    }

    public func notation(_ notation: NumberFormatStyleConfiguration.Notation) -> FloatingPointFormatStyle<Value> {
        var copy = self
        copy._options.notation = notation
        return copy
    }

    public func format(_ value: Value) -> String {
        _encoreFormatNumber(NSNumber(value: Double(value)), locale: locale, options: _options, numberStyle: .decimal, defaultFractionDigits: 15)
    }

    public func locale(_ locale: Locale) -> FloatingPointFormatStyle<Value> {
        var copy = self
        copy.locale = locale
        return copy
    }

    internal func _encoreNumberFormatter() -> NumberFormatter {
        let formatter = NumberFormatter()
        _encoreConfigureNumberFormatter(formatter, locale: locale, options: _options, numberStyle: .decimal, defaultFractionDigits: 15)
        return formatter
    }

    public struct Percent: Codable, Hashable, Sendable {
        public typealias Configuration = NumberFormatStyleConfiguration
        public var locale: Locale
        internal var _options = _EncoreNumberOptions()

        public init(locale: Locale = .autoupdatingCurrent) {
            self.locale = locale
        }

        public func grouping(_ group: NumberFormatStyleConfiguration.Grouping) -> Percent {
            var copy = self
            copy._options.grouping = group
            return copy
        }

        public func precision(_ p: NumberFormatStyleConfiguration.Precision) -> Percent {
            var copy = self
            copy._options.precision = p
            return copy
        }

        public func sign(strategy: NumberFormatStyleConfiguration.SignDisplayStrategy) -> Percent {
            var copy = self
            copy._options.sign = strategy
            return copy
        }

        public func decimalSeparator(strategy: NumberFormatStyleConfiguration.DecimalSeparatorDisplayStrategy) -> Percent {
            var copy = self
            copy._options.decimalSeparator = strategy
            return copy
        }

        public func rounded(rule: NumberFormatStyleConfiguration.RoundingRule = .toNearestOrEven, increment: Double? = nil) -> Percent {
            var copy = self
            copy._options.roundingRule = _EncoreRoundingRule(rule)
            copy._options.roundingIncrement = increment
            return copy
        }

        public func scale(_ multiplicand: Double) -> Percent {
            var copy = self
            copy._options.scale = multiplicand
            return copy
        }

        public func notation(_ notation: NumberFormatStyleConfiguration.Notation) -> Percent {
            var copy = self
            copy._options.notation = notation
            return copy
        }

        public func format(_ value: Value) -> String {
            _encoreFormatNumber(NSNumber(value: Double(value)), locale: locale, options: _options, numberStyle: .percent, defaultFractionDigits: 15)
        }

        public func locale(_ locale: Locale) -> Percent {
            var copy = self
            copy.locale = locale
            return copy
        }
    }
}

extension FloatingPointFormatStyle: Encore13::FormatStyle {
    public typealias FormatInput = Value
    public typealias FormatOutput = String
}

extension FloatingPointFormatStyle.Percent: Encore13::FormatStyle {
    public typealias FormatInput = Value
    public typealias FormatOutput = String
}

// MARK: - Number format style factories and formatted()

extension FormatStyle where Self == IntegerFormatStyle<Int> {
    public static var number: IntegerFormatStyle<Int> { IntegerFormatStyle<Int>() }
    public static var percent: IntegerFormatStyle<Int>.Percent { IntegerFormatStyle<Int>.Percent() }
}
extension FormatStyle where Self == IntegerFormatStyle<Int8> {
    public static var number: IntegerFormatStyle<Int8> { IntegerFormatStyle<Int8>() }
    public static var percent: IntegerFormatStyle<Int8>.Percent { IntegerFormatStyle<Int8>.Percent() }
}
extension FormatStyle where Self == IntegerFormatStyle<Int16> {
    public static var number: IntegerFormatStyle<Int16> { IntegerFormatStyle<Int16>() }
    public static var percent: IntegerFormatStyle<Int16>.Percent { IntegerFormatStyle<Int16>.Percent() }
}
extension FormatStyle where Self == IntegerFormatStyle<Int32> {
    public static var number: IntegerFormatStyle<Int32> { IntegerFormatStyle<Int32>() }
    public static var percent: IntegerFormatStyle<Int32>.Percent { IntegerFormatStyle<Int32>.Percent() }
}
extension FormatStyle where Self == IntegerFormatStyle<Int64> {
    public static var number: IntegerFormatStyle<Int64> { IntegerFormatStyle<Int64>() }
    public static var percent: IntegerFormatStyle<Int64>.Percent { IntegerFormatStyle<Int64>.Percent() }
}
extension FormatStyle where Self == IntegerFormatStyle<UInt> {
    public static var number: IntegerFormatStyle<UInt> { IntegerFormatStyle<UInt>() }
    public static var percent: IntegerFormatStyle<UInt>.Percent { IntegerFormatStyle<UInt>.Percent() }
}
extension FormatStyle where Self == IntegerFormatStyle<UInt8> {
    public static var number: IntegerFormatStyle<UInt8> { IntegerFormatStyle<UInt8>() }
    public static var percent: IntegerFormatStyle<UInt8>.Percent { IntegerFormatStyle<UInt8>.Percent() }
}
extension FormatStyle where Self == IntegerFormatStyle<UInt16> {
    public static var number: IntegerFormatStyle<UInt16> { IntegerFormatStyle<UInt16>() }
    public static var percent: IntegerFormatStyle<UInt16>.Percent { IntegerFormatStyle<UInt16>.Percent() }
}
extension FormatStyle where Self == IntegerFormatStyle<UInt32> {
    public static var number: IntegerFormatStyle<UInt32> { IntegerFormatStyle<UInt32>() }
    public static var percent: IntegerFormatStyle<UInt32>.Percent { IntegerFormatStyle<UInt32>.Percent() }
}
extension FormatStyle where Self == IntegerFormatStyle<UInt64> {
    public static var number: IntegerFormatStyle<UInt64> { IntegerFormatStyle<UInt64>() }
    public static var percent: IntegerFormatStyle<UInt64>.Percent { IntegerFormatStyle<UInt64>.Percent() }
}

extension FormatStyle where Self == FloatingPointFormatStyle<Double> {
    public static var number: FloatingPointFormatStyle<Double> { FloatingPointFormatStyle<Double>() }
    public static var percent: FloatingPointFormatStyle<Double>.Percent { FloatingPointFormatStyle<Double>.Percent() }
}
extension FormatStyle where Self == FloatingPointFormatStyle<Float> {
    public static var number: FloatingPointFormatStyle<Float> { FloatingPointFormatStyle<Float>() }
    public static var percent: FloatingPointFormatStyle<Float>.Percent { FloatingPointFormatStyle<Float>.Percent() }
}

extension BinaryInteger {
    public func formatted() -> String {
        IntegerFormatStyle<Self>().format(self)
    }

    public func formatted<S: Encore13::FormatStyle>(_ format: S) -> S.FormatOutput where S.FormatInput == Self {
        format.format(self)
    }
}

extension BinaryFloatingPoint {
    public func formatted() -> String {
        FloatingPointFormatStyle<Self>().format(self)
    }

    public func formatted<S: Encore13::FormatStyle>(_ format: S) -> S.FormatOutput where Self == S.FormatInput {
        format.format(self)
    }
}

// MARK: - Measurement.FormatStyle

private func _encoreMeasurementUnit(_ kind: Dimension.Type, _ locale: Locale) -> Dimension? {
    let region = locale.regionCode ?? ""
    let imperial = ["US", "LR", "MM"].contains(region)
    if kind == UnitTemperature.self {
        return ["US", "BS", "BZ", "KY", "PW", "FM", "MH", "LR"].contains(region) ? UnitTemperature.fahrenheit : UnitTemperature.celsius
    }
    if kind == UnitLength.self { return imperial ? UnitLength.miles : UnitLength.kilometers }
    if kind == UnitMass.self { return imperial ? UnitMass.pounds : UnitMass.kilograms }
    if kind == UnitSpeed.self { return imperial || region == "GB" ? UnitSpeed.milesPerHour : UnitSpeed.kilometersPerHour }
    if kind == UnitVolume.self { return imperial ? UnitVolume.gallons : UnitVolume.liters }
    return kind.baseUnit()
}

extension Measurement where UnitType: Dimension {
    public struct FormatStyle: Codable, Hashable, Sendable, Encore13::FormatStyle {
        public typealias FormatInput = Measurement<UnitType>
        public typealias FormatOutput = String

        public struct UnitWidth: Codable, Hashable, Sendable {
            fileprivate enum Value: String, Codable, Hashable, Sendable {
                case wide, abbreviated, narrow
            }

            fileprivate let value: Value

            fileprivate init(_ value: Value) {
                self.value = value
            }

            public static var wide: UnitWidth { .init(.wide) }
            public static var abbreviated: UnitWidth { .init(.abbreviated) }
            public static var narrow: UnitWidth { .init(.narrow) }

            public static func == (a: UnitWidth, b: UnitWidth) -> Bool {
                a.value == b.value
            }

            public func hash(into hasher: inout Hasher) {
                hasher.combine(value)
            }

            public func encode(to encoder: Encoder) throws {
                var container = encoder.singleValueContainer()
                try container.encode(value)
            }

            public init(from decoder: Decoder) throws {
                let container = try decoder.singleValueContainer()
                self.value = try container.decode(Value.self)
            }
        }

        public var width: UnitWidth
        public var locale: Locale
        public var numberFormatStyle: Encore13::FloatingPointFormatStyle<Double>?
        public var usage: MeasurementFormatUnitUsage<UnitType>?

        public init(
            width: UnitWidth,
            locale: Locale = .autoupdatingCurrent,
            usage: MeasurementFormatUnitUsage<UnitType> = .general,
            numberFormatStyle: Encore13::FloatingPointFormatStyle<Double>? = nil
        ) {
            self.width = width
            self.locale = locale
            self.usage = usage
            self.numberFormatStyle = numberFormatStyle
        }

        public func locale(_ locale: Locale) -> Measurement<UnitType>.Encore13::FormatStyle {
            var copy = self
            copy.locale = locale
            return copy
        }

        public func format(_ measurement: Measurement<UnitType>) -> String {
            let formatter = MeasurementFormatter()
            formatter.locale = locale
            switch width.value {
            case .wide: formatter.unitStyle = .long
            case .abbreviated: formatter.unitStyle = .short
            case .narrow: formatter.unitStyle = .short
            }
            // shortcut: usage-specific unit selection is approximated by the locale's general unit; upgrade when Dimension.forLocale (iOS 16) can be used.
            var value = measurement
            if usage?._encoreRaw != "asProvided" {
                if let target = _encoreMeasurementUnit(UnitType.self as Dimension.Type, locale) as? UnitType {
                    value = measurement.converted(to: target)
                }
            }
            formatter.unitOptions = .providedUnit
            if let numberFormatStyle = numberFormatStyle {
                formatter.numberFormatter = numberFormatStyle._encoreNumberFormatter()
            }
            return formatter.string(from: value)
        }
    }
}

extension Measurement where UnitType: Dimension {
    public func formatted<S: Encore13::FormatStyle>(_ style: S) -> S.FormatOutput where S.FormatInput == Measurement<UnitType> {
        style.format(self)
    }

    public func formatted() -> String {
        Measurement<UnitType>.Encore13::FormatStyle(width: .abbreviated).format(self)
    }
}

extension FormatStyle {
    public static func measurement<UnitType: Dimension>(
        width: Measurement<UnitType>.Encore13::FormatStyle.UnitWidth,
        usage: MeasurementFormatUnitUsage<UnitType> = .general,
        numberFormatStyle: Encore13::FloatingPointFormatStyle<Double>? = nil
    ) -> Self where Self == Measurement<UnitType>.Encore13::FormatStyle {
        Measurement<UnitType>.Encore13::FormatStyle(width: width, usage: usage, numberFormatStyle: numberFormatStyle)
    }
}

// MARK: - Date.now and ISO 8601 formatting

extension Date {
    public static var now: Date {
        Date()
    }
}

extension Date {
    public struct ISO8601FormatStyle: Codable, Hashable, Sendable {
        public enum TimeZoneSeparator: String, Codable, Hashable, Sendable {
            case colon = ":"
            case omitted = ""
        }

        public enum DateSeparator: String, Codable, Hashable, Sendable {
            case dash = "-"
            case omitted = ""
        }

        public enum TimeSeparator: String, Codable, Hashable, Sendable {
            case colon = ":"
            case omitted = ""
        }

        public enum DateTimeSeparator: String, Codable, Hashable, Sendable {
            case space = " "
            case standard = "'T'"
        }

        fileprivate enum Field: UInt8 {
            case year = 1
            case month = 2
            case weekOfYear = 4
            case day = 8
            case time = 16
            case timeZone = 32
        }

        public var timeSeparator: TimeSeparator
        public var includingFractionalSeconds: Bool
        public var timeZoneSeparator: TimeZoneSeparator
        public var dateSeparator: DateSeparator
        public var dateTimeSeparator: DateTimeSeparator
        public var timeZone: TimeZone
        private var _formatFields: UInt8

        @_disfavoredOverload
        public init(
            dateSeparator: DateSeparator = .dash,
            dateTimeSeparator: DateTimeSeparator = .standard,
            timeZone: TimeZone = TimeZone(secondsFromGMT: 0)!
        ) {
            self.dateSeparator = dateSeparator
            self.dateTimeSeparator = dateTimeSeparator
            self.timeSeparator = .colon
            self.timeZoneSeparator = .omitted
            self.includingFractionalSeconds = false
            self.timeZone = timeZone
            self._formatFields = 0
        }

        public init(
            dateSeparator: DateSeparator = .dash,
            dateTimeSeparator: DateTimeSeparator = .standard,
            timeSeparator: TimeSeparator = .colon,
            timeZoneSeparator: TimeZoneSeparator = .omitted,
            includingFractionalSeconds: Bool = false,
            timeZone: TimeZone = TimeZone(secondsFromGMT: 0)!
        ) {
            self.dateSeparator = dateSeparator
            self.dateTimeSeparator = dateTimeSeparator
            self.timeSeparator = timeSeparator
            self.timeZoneSeparator = timeZoneSeparator
            self.includingFractionalSeconds = includingFractionalSeconds
            self.timeZone = timeZone
            self._formatFields = 0
        }

        fileprivate var _effectiveFields: UInt8 {
            _formatFields == 0 ? (Field.year.rawValue | Field.month.rawValue | Field.day.rawValue | Field.time.rawValue | Field.timeZone.rawValue) : _formatFields
        }

        private func _inserting(_ field: Field) -> Date.Encore13::ISO8601FormatStyle {
            var copy = self
            copy._formatFields |= field.rawValue
            return copy
        }

        public func year() -> Date.Encore13::ISO8601FormatStyle { _inserting(.year) }
        public func weekOfYear() -> Date.Encore13::ISO8601FormatStyle { _inserting(.weekOfYear) }
        public func month() -> Date.Encore13::ISO8601FormatStyle { _inserting(.month) }
        public func day() -> Date.Encore13::ISO8601FormatStyle { _inserting(.day) }

        public func time(includingFractionalSeconds: Bool) -> Date.Encore13::ISO8601FormatStyle {
            var copy = _inserting(.time)
            copy.includingFractionalSeconds = includingFractionalSeconds
            return copy
        }

        public func timeZone(separator: TimeZoneSeparator) -> Date.Encore13::ISO8601FormatStyle {
            var copy = _inserting(.timeZone)
            copy.timeZoneSeparator = separator
            return copy
        }

        public func dateSeparator(_ separator: DateSeparator) -> Date.Encore13::ISO8601FormatStyle {
            var copy = self
            copy.dateSeparator = separator
            return copy
        }

        public func dateTimeSeparator(_ separator: DateTimeSeparator) -> Date.Encore13::ISO8601FormatStyle {
            var copy = self
            copy.dateTimeSeparator = separator
            return copy
        }

        public func timeSeparator(_ separator: TimeSeparator) -> Date.Encore13::ISO8601FormatStyle {
            var copy = self
            copy.timeSeparator = separator
            return copy
        }

        public func timeZoneSeparator(_ separator: TimeZoneSeparator) -> Date.Encore13::ISO8601FormatStyle {
            var copy = self
            copy.timeZoneSeparator = separator
            return copy
        }

        private static func _pad(_ value: Int, _ width: Int) -> String {
            let text = String(describing: value)
            if text.count >= width { return text }
            return String(repeating: "0", count: width - text.count) + text
        }

        public func format(_ value: Date) -> String {
            var calendar = Calendar(identifier: .iso8601)
            calendar.timeZone = timeZone
            let components = calendar.dateComponents(
                [.era, .year, .month, .weekOfYear, .yearForWeekOfYear, .weekday, .day, .hour, .minute, .second, .nanosecond],
                from: value
            )
            let fields = _effectiveFields
            func has(_ field: Field) -> Bool { (fields & field.rawValue) != 0 }
            var result = ""
            var needSeparator = false

            if has(.year) {
                if has(.weekOfYear), let weekYear = components.yearForWeekOfYear {
                    result += Self._pad(weekYear, 4)
                } else {
                    var year = components.year ?? 1970
                    if let era = components.era, era == 0 { year = 1 - year }
                    if year < 0 {
                        result += "-"
                        year = -year
                    }
                    result += Self._pad(year, 4)
                }
                needSeparator = true
            }

            if has(.month) {
                if needSeparator, dateSeparator == .dash { result += "-" }
                result += Self._pad(components.month ?? 1, 2)
                needSeparator = true
            }

            if has(.weekOfYear) {
                if needSeparator, dateSeparator == .dash { result += "-" }
                result += "W" + Self._pad(components.weekOfYear ?? 1, 2)
                needSeparator = true
            }

            if has(.day) {
                if needSeparator, dateSeparator == .dash { result += "-" }
                if has(.weekOfYear) {
                    var weekday = components.weekday ?? 1
                    if weekday >= 10 { weekday = 10 }
                    result += Self._pad(weekday == 1 ? 7 : weekday - 1, 2)
                } else if has(.month) {
                    result += Self._pad(components.day ?? 1, 2)
                } else {
                    let dayOfYear = calendar.ordinality(of: .day, in: .year, for: value) ?? 1
                    result += Self._pad(dayOfYear, 3)
                }
                needSeparator = true
            }

            if has(.time) {
                if needSeparator {
                    result += dateTimeSeparator == .space ? " " : "T"
                }
                let hour = components.hour ?? 0
                let minute = components.minute ?? 0
                let second = components.second ?? 0
                if timeSeparator == .colon {
                    result += Self._pad(hour, 2) + ":" + Self._pad(minute, 2) + ":" + Self._pad(second, 2)
                } else {
                    result += Self._pad(hour, 2) + Self._pad(minute, 2) + Self._pad(second, 2)
                }
                if includingFractionalSeconds {
                    var ns = components.nanosecond ?? 0
                    let ms = min(Int((Double(ns) / 1_000_000.0).rounded()), 999)
                    ns = ms * 1_000_000
                    let shown = Int((Double(ns) / 1_000_000.0).rounded(.towardZero))
                    result += "." + Self._pad(shown, 3)
                }
                needSeparator = true
            }

            if has(.timeZone) {
                let offset = timeZone.secondsFromGMT(for: value)
                let seconds = (-18 * 3600 < offset && offset < 18 * 3600) ? offset : 0
                if seconds == 0 {
                    result += "Z"
                } else {
                    let absolute = abs(seconds)
                    let hour = absolute / 3600
                    let remaining = absolute % 3600
                    let minute = remaining / 60
                    let second = remaining % 60
                    result += seconds < 0 ? "-" : "+"
                    result += Self._pad(hour, 2)
                    if timeZoneSeparator == .colon { result += ":" }
                    result += Self._pad(minute, 2)
                    if second != 0 {
                        if timeZoneSeparator == .colon { result += ":" }
                        result += Self._pad(second, 2)
                    }
                }
            }
            return result
        }
    }
}

extension Date.Encore13::ISO8601FormatStyle: Encore13::FormatStyle {
    public typealias FormatInput = Date
    public typealias FormatOutput = String
}

extension Date.Encore13::ISO8601FormatStyle: Encore13::ParseStrategy {
    public typealias ParseInput = String
    public typealias ParseOutput = Date

    public func parse(_ value: String) throws -> Date {
        let scalars = Array(value.unicodeScalars)
        var index = 0
        func isDigit(_ scalar: Unicode.Scalar) -> Bool {
            scalar.value >= 48 && scalar.value <= 57
        }
        func readDigits(_ maxCount: Int) -> Int? {
            var count = 0
            var result = 0
            while index < scalars.count, count < maxCount, isDigit(scalars[index]) {
                result = result * 10 + Int(scalars[index].value - 48)
                index += 1
                count += 1
            }
            return count == 0 ? nil : result
        }
        func expect(_ scalar: Unicode.Scalar) -> Bool {
            guard index < scalars.count, scalars[index] == scalar else { return false }
            index += 1
            return true
        }
        func fail() -> Error {
            CocoaError(.formatting, userInfo: [NSDebugDescriptionErrorKey: "Cannot parse \(value) as an ISO 8601 date."])
        }

        let fields = _effectiveFields
        func has(_ field: Field) -> Bool { (fields & field.rawValue) != 0 }

        var year: Int?
        var month: Int?
        var weekOfYear: Int?
        var weekday: Int?
        var day: Int?
        var dayOfYear: Int?
        var hour: Int?
        var minute: Int?
        var second: Int?
        var nanosecond: Int?
        var parsedTimeZone = timeZone
        var needSeparator = false

        if has(.year) {
            var negative = false
            if index < scalars.count, scalars[index] == "-" {
                negative = true
                index += 1
            }
            guard let y = readDigits(4) else { throw fail() }
            year = negative ? -y : y
            needSeparator = true
        }
        if has(.month) {
            if needSeparator, dateSeparator == .dash, !expect("-") { throw fail() }
            guard let m = readDigits(2) else { throw fail() }
            month = m
            needSeparator = true
        }
        if has(.weekOfYear) {
            if needSeparator, dateSeparator == .dash, !expect("-") { throw fail() }
            guard expect("W"), let w = readDigits(2) else { throw fail() }
            weekOfYear = w
            needSeparator = true
        }
        if has(.day) {
            if needSeparator, dateSeparator == .dash, !expect("-") { throw fail() }
            if has(.weekOfYear) {
                guard let d = readDigits(2) else { throw fail() }
                weekday = (d % 7) + 1
            } else if has(.month) {
                guard let d = readDigits(2) else { throw fail() }
                day = d
            } else {
                guard let d = readDigits(3) else { throw fail() }
                dayOfYear = d
            }
            needSeparator = true
        }
        if has(.time) {
            if needSeparator {
                if dateTimeSeparator == .space {
                    guard expect(" ") else { throw fail() }
                } else {
                    guard expect("T") else { throw fail() }
                }
            }
            if timeSeparator == .colon {
                guard let h = readDigits(2), expect(":"), let m = readDigits(2), expect(":"), let s = readDigits(2) else { throw fail() }
                hour = h; minute = m; second = min(s, 59)
            } else {
                guard let h = readDigits(2), let m = readDigits(2), let s = readDigits(2) else { throw fail() }
                hour = h; minute = m; second = min(s, 59)
            }
            if index < scalars.count, scalars[index] == "." {
                index += 1
                var digits = 0
                var value = 0
                while index < scalars.count, isDigit(scalars[index]) {
                    if digits < 9 { value = value * 10 + Int(scalars[index].value - 48) }
                    digits += 1
                    index += 1
                }
                if digits == 0 { throw fail() }
                var ns = value
                var remaining = 9 - min(digits, 9)
                while remaining > 0 { ns *= 10; remaining -= 1 }
                nanosecond = ns
            }
            needSeparator = true
        }
        if has(.timeZone) {
            guard index < scalars.count else { throw fail() }
            let marker = scalars[index]
            index += 1
            if marker == "Z" || marker == "z" {
                parsedTimeZone = TimeZone(secondsFromGMT: 0)!
            } else if marker == "+" || marker == "-" {
                guard let h = readDigits(2) else { throw fail() }
                var m = 0
                var s = 0
                if index < scalars.count, scalars[index] == ":" { index += 1 }
                if index < scalars.count, isDigit(scalars[index]) { m = readDigits(2) ?? 0 }
                if index < scalars.count, scalars[index] == ":" { index += 1 }
                if index < scalars.count, isDigit(scalars[index]) { s = readDigits(2) ?? 0 }
                let offset = h * 3600 + m * 60 + s
                guard offset < 24 * 3600, let zone = TimeZone(secondsFromGMT: marker == "-" ? -offset : offset) else { throw fail() }
                parsedTimeZone = zone
            } else {
                throw fail()
            }
        }
        guard index == scalars.count else { throw fail() }

        var components = DateComponents()
        components.calendar = Calendar(identifier: .iso8601)
        components.timeZone = parsedTimeZone
        if let year = year {
            if has(.weekOfYear) {
                components.yearForWeekOfYear = year
            } else {
                components.year = year
            }
        } else if !has(.weekOfYear) {
            components.year = 1970
        }
        components.month = month ?? (has(.weekOfYear) ? nil : 1)
        components.day = day ?? dayOfYear
        components.weekOfYear = weekOfYear
        components.weekday = weekday
        components.hour = hour ?? 0
        components.minute = minute ?? 0
        components.second = second ?? 0
        components.nanosecond = nanosecond ?? 0
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = parsedTimeZone
        guard let date = calendar.date(from: components) else { throw fail() }
        return date
    }
}

extension Date.Encore13::ISO8601FormatStyle: Encore13::ParseableFormatStyle {
    public typealias Strategy = Date.Encore13::ISO8601FormatStyle
    public var parseStrategy: Date.Encore13::ISO8601FormatStyle { self }
}

extension Date {
    public func ISO8601Format(_ style: Date.Encore13::ISO8601FormatStyle = .init()) -> String {
        style.format(self)
    }
}

extension FormatStyle where Self == Date.Encore13::ISO8601FormatStyle {
    public static var iso8601: Date.Encore13::ISO8601FormatStyle { Date.Encore13::ISO8601FormatStyle() }
}

extension ParseableFormatStyle where Self == Date.Encore13::ISO8601FormatStyle {
    public static var iso8601: Date.Encore13::ISO8601FormatStyle { Date.Encore13::ISO8601FormatStyle() }
}

// MARK: - AttributedString markdown

extension AttributedString {
    public struct MarkdownParsingOptions: Sendable {
        public enum FailurePolicy: Int, Hashable, Sendable {
            case throwError
            case returnPartiallyParsedIfPossible
        }

        public enum InterpretedSyntax: Int, Hashable, Sendable {
            case full
            case inlineOnly
            case inlineOnlyPreservingWhitespace
        }

        public var allowsExtendedAttributes: Bool
        public var interpretedSyntax: InterpretedSyntax
        public var failurePolicy: FailurePolicy
        public var languageCode: String?

        public init(
            allowsExtendedAttributes: Bool = false,
            interpretedSyntax: InterpretedSyntax = .full,
            failurePolicy: FailurePolicy = .throwError,
            languageCode: String? = nil
        ) {
            self.allowsExtendedAttributes = allowsExtendedAttributes
            self.interpretedSyntax = interpretedSyntax
            self.failurePolicy = failurePolicy
            self.languageCode = languageCode
        }
    }

    public init(markdown: String, options: MarkdownParsingOptions = .init(), baseURL: URL? = nil) throws {
        let parser = _EncoreMarkdownParser(markdown: markdown, options: options, baseURL: baseURL)
        self = parser.parse()
    }

    public init(markdown: Data, options: MarkdownParsingOptions = .init(), baseURL: URL? = nil) throws {
        guard let string = String(data: markdown, encoding: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        try self.init(markdown: string, options: options, baseURL: baseURL)
    }

    public init(contentsOf url: URL, options: MarkdownParsingOptions = .init(), baseURL: URL? = nil) throws {
        let data = try Data(contentsOf: url)
        try self.init(markdown: data, options: options, baseURL: baseURL)
    }
}

extension AttributedString.MarkdownParsingOptions: Equatable {}

public struct InlinePresentationIntent: OptionSet, Hashable, Codable, Sendable {
    public let rawValue: UInt

    public init(rawValue: UInt) {
        self.rawValue = rawValue
    }

    public static let emphasized = InlinePresentationIntent(rawValue: 1 << 0)
    public static let stronglyEmphasized = InlinePresentationIntent(rawValue: 1 << 1)
    public static let code = InlinePresentationIntent(rawValue: 1 << 2)
    public static let strikethrough = InlinePresentationIntent(rawValue: 1 << 5)
    public static let softBreak = InlinePresentationIntent(rawValue: 1 << 6)
    public static let lineBreak = InlinePresentationIntent(rawValue: 1 << 7)
    public static let inlineHTML = InlinePresentationIntent(rawValue: 1 << 8)
    public static let blockHTML = InlinePresentationIntent(rawValue: 1 << 9)
}

extension AttributeScopes.FoundationAttributes {
    @frozen public enum LinkAttribute: CodableAttributedStringKey {
        public typealias Value = URL
        public static let name = "NSLink"
    }

    @frozen public enum InlinePresentationIntentAttribute: CodableAttributedStringKey, ObjectiveCConvertibleAttributedStringKey {
        public typealias Value = InlinePresentationIntent
        public typealias ObjectiveCValue = NSNumber
        public static let name = "NSInlinePresentationIntent"

        public static func objectiveCValue(for value: InlinePresentationIntent) throws -> NSNumber {
            NSNumber(value: value.rawValue)
        }

        public static func value(for object: NSNumber) throws -> InlinePresentationIntent {
            InlinePresentationIntent(rawValue: object.uintValue)
        }
    }

    public var link: AttributeScopes.FoundationAttributes.LinkAttribute {
        unsafeBitCast((), to: AttributeScopes.FoundationAttributes.LinkAttribute.self)
    }

    public var inlinePresentationIntent: AttributeScopes.FoundationAttributes.InlinePresentationIntentAttribute {
        unsafeBitCast((), to: AttributeScopes.FoundationAttributes.InlinePresentationIntentAttribute.self)
    }
}

extension AttributeDynamicLookup {
    public subscript<T>(dynamicMember keyPath: KeyPath<AttributeScopes.FoundationAttributes, T>) -> T where T: AttributedStringKey {
        unsafeBitCast((), to: T.self)
    }
}

private struct _EncoreMarkdownStyle {
    var intents: InlinePresentationIntent = []
    var link: URL?
}

private final class _EncoreMarkdownParser {
    private let scalars: [Unicode.Scalar]
    private let options: AttributedString.MarkdownParsingOptions
    private let baseURL: URL?
    private var output = ""
    private var attributes: [[String: AnyHashable]] = []
    private var collapseWhitespace = false
    private var pendingSpace = false

    init(markdown: String, options: AttributedString.MarkdownParsingOptions, baseURL: URL?) {
        self.scalars = Array(markdown.unicodeScalars)
        self.options = options
        self.baseURL = baseURL
    }

    func parse() -> AttributedString {
        switch options.interpretedSyntax {
        case .full:
            parseFull()
        case .inlineOnly:
            collapseWhitespace = true
            parseInline(0, scalars.count, style: _EncoreMarkdownStyle(), allowLinks: true)
        case .inlineOnlyPreservingWhitespace:
            parseInline(0, scalars.count, style: _EncoreMarkdownStyle(), allowLinks: true)
        }
        return AttributedString(text: output, attributes: attributes)
    }

    private func isWhitespace(_ scalar: Unicode.Scalar) -> Bool {
        let v = scalar.value
        return v == 32 || v == 9 || v == 10 || v == 13
    }

    private func appendScalar(_ scalar: Unicode.Scalar, style: _EncoreMarkdownStyle) {
        var values: [String: AnyHashable] = [:]
        if !style.intents.isEmpty {
            values[AttributeScopes.FoundationAttributes.InlinePresentationIntentAttribute.name] = AnyHashable(style.intents)
        }
        if let link = style.link {
            values[AttributeScopes.FoundationAttributes.LinkAttribute.name] = AnyHashable(link)
        }
        output.unicodeScalars.append(scalar)
        attributes.append(values)
    }

    private func emit(_ scalar: Unicode.Scalar, style: _EncoreMarkdownStyle) {
        if collapseWhitespace {
            if isWhitespace(scalar) {
                if !attributes.isEmpty { pendingSpace = true }
                return
            }
            if pendingSpace {
                pendingSpace = false
                appendScalar(" ", style: style)
            }
        }
        appendScalar(scalar, style: style)
    }

    private func string(from range: Range<Int>) -> String {
        var result = ""
        result.unicodeScalars.append(contentsOf: scalars[range])
        return result
    }

    private func string(from scalar: Unicode.Scalar) -> String {
        var result = ""
        result.unicodeScalars.append(scalar)
        return result
    }

    private func emit(_ range: Range<Int>, style: _EncoreMarkdownStyle, literal: Bool = false) {
        guard !range.isEmpty else { return }
        for index in range {
            if literal { appendScalar(scalars[index], style: style) } else { emit(scalars[index], style: style) }
        }
    }

    private func isASCIIPunctuation(_ value: UInt32) -> Bool {
        (value >= 33 && value <= 47) || (value >= 58 && value <= 64) || (value >= 91 && value <= 96) || (value >= 123 && value <= 126)
    }

    private func findClosing(_ value: UInt32, count: Int, from start: Int, to end: Int) -> Int? {
        var index = start
        while index < end {
            let current = scalars[index].value
            if current == 92 {
                index += 2
                continue
            }
            if current == value {
                var run = 1
                while index + run < end, scalars[index + run].value == value { run += 1 }
                if run == count { return index }
                index += run
                continue
            }
            index += 1
        }
        return nil
    }

    private func parseInline(_ start: Int, _ end: Int, style: _EncoreMarkdownStyle, allowLinks: Bool) {
        var index = start
        while index < end {
            let scalar = scalars[index]
            let value = scalar.value

            if value == 92 { // backslash escape
                if index + 1 < end, isASCIIPunctuation(scalars[index + 1].value) {
                    emit(scalars[index + 1], style: style)
                    index += 2
                    continue
                }
                emit(scalar, style: style)
                index += 1
                continue
            }

            if value == 96 { // code span
                var run = 1
                while index + run < end, scalars[index + run].value == 96 { run += 1 }
                if let close = findClosing(96, count: run, from: index + run, to: end) {
                    var contentStart = index + run
                    var contentEnd = close
                    if contentStart < contentEnd, scalars[contentStart].value == 32, scalars[contentEnd - 1].value == 32 {
                        let allSpaces = (contentStart..<contentEnd).allSatisfy { scalars[$0].value == 32 }
                        if !allSpaces { contentStart += 1; contentEnd -= 1 }
                    }
                    var codeStyle = style
                    codeStyle.intents.insert(.code)
                    emit(contentStart..<contentEnd, style: codeStyle, literal: true)
                    index = close + run
                    continue
                }
                emit(scalar, style: style)
                index += 1
                continue
            }

            if value == 42 || value == 95 || value == 126 { // * _ ~
                var run = 1
                while index + run < end, scalars[index + run].value == value { run += 1 }
                if value == 126 {
                    if run >= 2, let close = findClosing(126, count: 2, from: index + 2, to: end) {
                        var inner = style
                        inner.intents.insert(.strikethrough)
                        parseInline(index + 2, close, style: inner, allowLinks: allowLinks)
                        index = close + 2
                        continue
                    }
                    emit(scalar, style: style)
                    index += 1
                    continue
                }
                let previousIsWord = index > start && ((scalars[index - 1].value >= 48 && scalars[index - 1].value <= 57) || (scalars[index - 1].value >= 65 && scalars[index - 1].value <= 90) || (scalars[index - 1].value >= 97 && scalars[index - 1].value <= 122))
                if value == 95 && previousIsWord {
                    emit(scalar, style: style)
                    index += 1
                    continue
                }
                if run <= 3, let close = findClosing(value, count: run, from: index + run, to: end) {
                    var inner = style
                    if run == 3 {
                        inner.intents.insert(.stronglyEmphasized)
                        inner.intents.insert(.emphasized)
                    } else if run == 2 {
                        inner.intents.insert(.stronglyEmphasized)
                    } else {
                        inner.intents.insert(.emphasized)
                    }
                    parseInline(index + run, close, style: inner, allowLinks: allowLinks)
                    index = close + run
                    continue
                }
                emit(scalar, style: style)
                index += 1
                continue
            }

            if value == 91, allowLinks { // [
                if let close = findClosingBracket(from: index + 1, to: end),
                   close + 1 < end, scalars[close + 1].value == 40,
                   let paren = findClosingParen(from: close + 2, to: end) {
                    let destinationRange = (close + 2)..<paren
                    let rawDestination = string(from: destinationRange).trimmingCharacters(in: .whitespacesAndNewlines)
                    let destination: String
                    if rawDestination.hasPrefix("<") {
                        if let closingAngle = rawDestination.firstIndex(of: ">") {
                            destination = String(rawDestination[rawDestination.index(after: rawDestination.startIndex)..<closingAngle])
                        } else {
                            destination = rawDestination
                        }
                    } else if let space = rawDestination.firstIndex(where: { $0 == " " || $0 == "\t" }) {
                        destination = String(rawDestination[..<space])
                    } else {
                        destination = rawDestination
                    }
                    let url: URL?
                    if let baseURL = baseURL, !destination.isEmpty, let resolved = URL(string: destination, relativeTo: baseURL) {
                        url = resolved.absoluteURL
                    } else {
                        url = destination.isEmpty ? nil : URL(string: destination)
                    }
                    if let url = url {
                        var linkStyle = style
                        linkStyle.link = url
                        parseInline(index + 1, close, style: linkStyle, allowLinks: false)
                        index = paren + 1
                        continue
                    }
                }
                emit(scalar, style: style)
                index += 1
                continue
            }

            if value == 60, allowLinks { // <autolink>
                if let close = findClosingAngle(from: index + 1, to: end) {
                    let content = string(from: (index + 1)..<close)
                    var candidate = content
                    if !content.contains("://") && !content.lowercased().hasPrefix("mailto:") && content.contains("@") && !content.contains(" ") {
                        candidate = "mailto:" + content
                    }
                    if !content.contains(" "), let url = URL(string: candidate), candidate.contains(":") {
                        var linkStyle = style
                        linkStyle.link = url
                        emit((index + 1)..<close, style: linkStyle)
                        index = close + 1
                        continue
                    }
                }
                emit(scalar, style: style)
                index += 1
                continue
            }

            if value == 38 { // entity
                if let decoded = decodeEntity(from: index, to: end) {
                    for scalar in decoded.1.unicodeScalars { emit(scalar, style: style) }
                    index = decoded.0
                    continue
                }
                emit(scalar, style: style)
                index += 1
                continue
            }

            emit(scalar, style: style)
            index += 1
        }
    }

    private func findClosingBracket(from start: Int, to end: Int) -> Int? {
        var depth = 1
        var index = start
        while index < end {
            let value = scalars[index].value
            if value == 92 { index += 2; continue }
            if value == 91 { depth += 1 }
            if value == 93 {
                depth -= 1
                if depth == 0 { return index }
            }
            index += 1
        }
        return nil
    }

    private func findClosingParen(from start: Int, to end: Int) -> Int? {
        var depth = 1
        var index = start
        while index < end {
            let value = scalars[index].value
            if value == 92 { index += 2; continue }
            if value == 40 { depth += 1 }
            if value == 41 {
                depth -= 1
                if depth == 0 { return index }
            }
            index += 1
        }
        return nil
    }

    private func findClosingAngle(from start: Int, to end: Int) -> Int? {
        var index = start
        while index < end {
            let value = scalars[index].value
            if value == 62 { return index }
            if value == 60 || value == 10 { return nil }
            index += 1
        }
        return nil
    }

    private func decodeEntity(from start: Int, to end: Int) -> (Int, String)? {
        var index = start + 1
        var length = 0
        while index < end, scalars[index].value != 59, length < 10 {
            index += 1
            length += 1
        }
        guard index < end, scalars[index].value == 59, index > start + 1 else { return nil }
        let body = string(from: (start + 1)..<index)
        let decoded: String?
        switch body {
        case "amp": decoded = "&"
        case "lt": decoded = "<"
        case "gt": decoded = ">"
        case "quot": decoded = "\""
        case "apos": decoded = "'"
        case "nbsp": decoded = " "
        default:
            if body.hasPrefix("#x") || body.hasPrefix("#X") {
                let hex = String(body.dropFirst(2))
                if let value = UInt32(hex, radix: 16), let scalar = UnicodeScalar(value) {
                    decoded = string(from: scalar)
                } else {
                    decoded = nil
                }
            } else if body.hasPrefix("#") {
                if let value = UInt32(String(body.dropFirst())), let scalar = UnicodeScalar(value) {
                    decoded = string(from: scalar)
                } else {
                    decoded = nil
                }
            } else {
                decoded = nil
            }
        }
        if let decoded = decoded { return (index + 1, decoded) }
        return nil
    }

    private func parseFull() {
        var lineStart = 0
        var fenceScalar: UInt32?
        var fenceCount = 0
        while lineStart < scalars.count {
            var lineEnd = lineStart
            while lineEnd < scalars.count, scalars[lineEnd].value != 10 { lineEnd += 1 }
            let hasNewline = lineEnd < scalars.count
            var contentStart = lineStart
            while contentStart < lineEnd, contentStart - lineStart < 3, scalars[contentStart].value == 32 { contentStart += 1 }
            var breakAfterLine = true

            if let fence = fenceScalar {
                var run = 0
                var index = contentStart
                while index < lineEnd, scalars[index].value == fence { run += 1; index += 1 }
                if run >= fenceCount {
                    fenceScalar = nil
                    fenceCount = 0
                    breakAfterLine = false
                } else {
                    var codeStyle = _EncoreMarkdownStyle()
                    codeStyle.intents.insert(.code)
                    emit(contentStart..<lineEnd, style: codeStyle, literal: true)
                }
            } else {
                var fenceOpened = false
                if contentStart < lineEnd, scalars[contentStart].value == 96 || scalars[contentStart].value == 126 {
                    let marker = scalars[contentStart].value
                    var run = 0
                    var index = contentStart
                    while index < lineEnd, scalars[index].value == marker { run += 1; index += 1 }
                    if run >= 3 {
                        fenceScalar = marker
                        fenceCount = run
                        fenceOpened = true
                        breakAfterLine = false
                    }
                }
                if !fenceOpened {
                    var content = contentStart
                    var headingCount = 0
                    while content < lineEnd, scalars[content].value == 35, headingCount < 6 { headingCount += 1; content += 1 }
                    if headingCount > 0, content == lineEnd || scalars[content].value == 32 {
                        if content < lineEnd, scalars[content].value == 32 { content += 1 }
                        var trimmedEnd = lineEnd
                        while trimmedEnd > content, scalars[trimmedEnd - 1].value == 32 || scalars[trimmedEnd - 1].value == 35 { trimmedEnd -= 1 }
                        parseInline(content, trimmedEnd, style: _EncoreMarkdownStyle(), allowLinks: true)
                    } else {
                        var quoteDepth = 0
                        var cursor = contentStart
                        while cursor < lineEnd, scalars[cursor].value == 62 {
                            cursor += 1
                            if cursor < lineEnd, scalars[cursor].value == 32 { cursor += 1 }
                            quoteDepth += 1
                        }
                        if quoteDepth > 0 {
                            parseInline(cursor, lineEnd, style: _EncoreMarkdownStyle(), allowLinks: true)
                        } else {
                            let listStart = cursor
                            var markerEnd: Int?
                            if cursor < lineEnd, scalars[cursor].value == 45 || scalars[cursor].value == 43 || scalars[cursor].value == 42 {
                                if cursor + 1 < lineEnd, scalars[cursor + 1].value == 32 {
                                    markerEnd = cursor + 2
                                }
                            } else if cursor < lineEnd {
                                var digitIndex = cursor
                                while digitIndex < lineEnd, scalars[digitIndex].value >= 48, scalars[digitIndex].value <= 57 { digitIndex += 1 }
                                if digitIndex > cursor, digitIndex < lineEnd,
                                   scalars[digitIndex].value == 46 || scalars[digitIndex].value == 41,
                                   digitIndex + 1 < lineEnd, scalars[digitIndex + 1].value == 32 {
                                    markerEnd = digitIndex + 2
                                }
                            }
                            if let markerEnd = markerEnd, markerEnd > listStart {
                                parseInline(markerEnd, lineEnd, style: _EncoreMarkdownStyle(), allowLinks: true)
                            } else {
                                parseInline(lineStart, lineEnd, style: _EncoreMarkdownStyle(), allowLinks: true)
                            }
                        }
                    }
                }
            }

            if hasNewline, breakAfterLine {
                emit("\n", style: _EncoreMarkdownStyle())
            }
            lineStart = lineEnd + (hasNewline ? 1 : 0)
        }
    }
}

// MARK: - FileHandle

extension FileHandle {
    public func read(upToCount count: Int) throws -> Data? {
        if count < 0 {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(EINVAL), userInfo: nil)
        }
        if count == 0 { return Data() }
        let descriptor = fileDescriptor
        guard descriptor >= 0 else { throw CocoaError(.fileReadUnknown) }
        var data = Data()
        var remaining = count
        var buffer = [UInt8](repeating: 0, count: min(count, 65536))
        while remaining > 0 {
            let request = min(remaining, buffer.count)
            let readCount = buffer.withUnsafeMutableBytes { raw -> Int in
                Darwin.read(descriptor, raw.baseAddress, request)
            }
            if readCount < 0 {
                if errno == EINTR { continue }
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: nil)
            }
            if readCount == 0 { break }
            data.append(contentsOf: buffer[0..<readCount])
            remaining -= readCount
        }
        return data.isEmpty ? nil : data
    }

    public func write<T: DataProtocol>(contentsOf data: T) throws {
        let descriptor = fileDescriptor
        guard descriptor >= 0 else { throw CocoaError(.fileWriteUnknown) }
        for region in data.regions {
            try region.withUnsafeBytes { raw in
                guard let base = raw.baseAddress, raw.count > 0 else { return }
                var written = 0
                while written < raw.count {
                    let count = Darwin.write(descriptor, base.advanced(by: written), raw.count - written)
                    if count < 0 {
                        if errno == EINTR { continue }
                        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: nil)
                    }
                    if count == 0 {
                        throw CocoaError(.fileWriteUnknown)
                    }
                    written += count
                }
            }
        }
    }

    public func offset() throws -> UInt64 {
        let descriptor = fileDescriptor
        guard descriptor >= 0 else { throw CocoaError(.fileReadUnknown) }
        let result = Darwin.lseek(descriptor, 0, SEEK_CUR)
        if result < 0 {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: nil)
        }
        return UInt64(result)
    }

    @discardableResult
    public func seekToEnd() throws -> UInt64 {
        let descriptor = fileDescriptor
        guard descriptor >= 0 else { throw CocoaError(.fileReadUnknown) }
        let result = Darwin.lseek(descriptor, 0, SEEK_END)
        if result < 0 {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: nil)
        }
        return UInt64(result)
    }
}

// MARK: - URLSession async wrappers

extension URLSession {
    public func data(for request: URLRequest, delegate: URLSessionTaskDelegate? = nil) async throws -> (Data, URLResponse) {
        try await _encoreAsyncData(for: request)
    }

    public func data(from url: URL, delegate: URLSessionTaskDelegate? = nil) async throws -> (Data, URLResponse) {
        try await _encoreAsyncData(for: URLRequest(url: url))
    }

    public func upload(for request: URLRequest, from bodyData: Data, delegate: URLSessionTaskDelegate? = nil) async throws -> (Data, URLResponse) {
        try await _encoreAsyncUpload(for: request, bodyData: bodyData)
    }

    internal func _encoreAsyncData(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<(Data, URLResponse), Error>) in
            let task = self.dataTask(with: request) { data, response, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let response = response else {
                    continuation.resume(throwing: URLError(.badServerResponse))
                    return
                }
                continuation.resume(returning: (data ?? Data(), response))
            }
            task.resume()
        }
    }

    internal func _encoreAsyncUpload(for request: URLRequest, bodyData: Data) async throws -> (Data, URLResponse) {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<(Data, URLResponse), Error>) in
            // shortcut: per-task URLSessionTaskDelegate is ignored on iOS 13 (per-task delegate support is iOS 15+); use a session delegate until iOS 15.
            let task = self.uploadTask(with: request, from: bodyData) { data, response, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let response = response else {
                    continuation.resume(throwing: URLError(.badServerResponse))
                    return
                }
                continuation.resume(returning: (data ?? Data(), response))
            }
            task.resume()
        }
    }
}

// MARK: - URLSession.AsyncBytes & _AsyncBytesBuffer (iOS 15)

public struct _AsyncBytesBuffer {
    private var data: Data
    private var offset: Int

    public init(data: Data = Data()) {
        self.data = data
        self.offset = 0
    }

    public mutating func reloadBufferAndNext() async throws -> UInt8? {
        guard offset < data.count else { return nil }
        let byte = data[data.index(data.startIndex, offsetBy: offset)]
        offset += 1
        return byte
    }
}

extension URLSession {
    public struct AsyncBytes: AsyncSequence {
        public typealias Element = UInt8
        private let data: Data

        public init(data: Data = Data()) {
            self.data = data
        }

        public struct Iterator: AsyncIteratorProtocol {
            public var buffer: _AsyncBytesBuffer
            public mutating func next() async throws -> UInt8? {
                try await buffer.reloadBufferAndNext()
            }
        }

        public func makeAsyncIterator() -> Iterator {
            Iterator(buffer: _AsyncBytesBuffer(data: data))
        }
    }

    @_silgen_name("$sSo12NSURLSessionC10FoundationE5bytes3for8delegateAbCE10AsyncBytesV_So13NSURLResponseCtAC10URLRequestV_So0A12TaskDelegate_pSgtYaKF")
    public func _encoreBytes(
        for request: URLRequest,
        delegate: URLSessionTaskDelegate? = nil
    ) async throws -> (URLSession.Encore13::AsyncBytes, URLResponse) {
        let (data, response) = try await self._encoreAsyncData(for: request)
        return (URLSession.Encore13::AsyncBytes(data: data), response)
    }
}
