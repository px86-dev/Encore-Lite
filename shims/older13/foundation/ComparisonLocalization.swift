// Foundation seam: iOS 15+ sorting comparators and localization value helpers on iOS 13.
import Foundation

// MARK: - Sorting

@frozen public enum SortOrder: Hashable, Codable, Sendable {
    case forward
    case reverse

    public static func == (a: SortOrder, b: SortOrder) -> Bool {
        switch (a, b) {
        case (.forward, .forward), (.reverse, .reverse):
            return true
        default:
            return false
        }
    }

    public func hash(into hasher: inout Hasher) {
        switch self {
        case .forward:
            hasher.combine(0)
        case .reverse:
            hasher.combine(1)
        }
    }
}

public protocol SortComparator<Compared>: Hashable, Sendable {
    associatedtype Compared
    func compare(_ lhs: Self.Compared, _ rhs: Self.Compared) -> ComparisonResult
    var order: SortOrder { get set }
}

@inline(__always)
private func _encoreApplyOrder(_ result: ComparisonResult, _ order: SortOrder) -> ComparisonResult {
    guard order == .reverse else { return result }
    switch result {
    case .orderedAscending: return .orderedDescending
    case .orderedDescending: return .orderedAscending
    default: return .orderedSame
    }
}

private final class _EncoreSortDescriptorBox: @unchecked Sendable {
    let descriptor: NSSortDescriptor

    init(_ descriptor: NSSortDescriptor) {
        self.descriptor = descriptor
    }
}

private func _encoreSelectorName(_ selector: Selector?) -> String? {
    guard let selector = selector else { return nil }
    return NSStringFromSelector(selector)
}

public struct SortDescriptor<Compared>: SortComparator, Codable, Sendable {
    public var order: SortOrder
    private let _box: _EncoreSortDescriptorBox
    private let _boxOrder: SortOrder

    private enum CodingKeys: String, CodingKey {
        case order
        case key
        case selector
    }

    public init?(_ descriptor: NSSortDescriptor, comparing comparedType: Compared.Type) where Compared: NSObject {
        guard descriptor.key != nil else { return nil }
        let order: SortOrder = descriptor.ascending ? .forward : .reverse
        self.order = order
        self._boxOrder = order
        self._box = _EncoreSortDescriptorBox(descriptor)
    }

    public func compare(_ lhs: Compared, _ rhs: Compared) -> ComparisonResult {
        let result = _box.descriptor.compare(lhs, to: rhs)
        guard order != _boxOrder else { return result }
        return _encoreApplyOrder(result, .reverse)
    }

    public static func == (a: SortDescriptor<Compared>, b: SortDescriptor<Compared>) -> Bool {
        guard a.order == b.order else { return false }
        let left = a._box.descriptor
        let right = b._box.descriptor
        return left.key == right.key && _encoreSelectorName(left.selector) == _encoreSelectorName(right.selector)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(order)
        hasher.combine(_box.descriptor.key)
        hasher.combine(_encoreSelectorName(_box.descriptor.selector))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(order, forKey: .order)
        try container.encodeIfPresent(_box.descriptor.key, forKey: .key)
        try container.encodeIfPresent(_encoreSelectorName(_box.descriptor.selector), forKey: .selector)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let order = try container.decode(SortOrder.self, forKey: .order)
        let key = try container.decodeIfPresent(String.self, forKey: .key)
        let selectorName = try container.decodeIfPresent(String.self, forKey: .selector)
        var selector: Selector? = nil
        if let selectorName = selectorName {
            selector = NSSelectorFromString(selectorName)
        }
        let descriptor = NSSortDescriptor(key: key, ascending: order == .forward, selector: selector)
        self.order = order
        self._boxOrder = order
        self._box = _EncoreSortDescriptorBox(descriptor)
    }

    var _encoreBaseDescriptor: NSSortDescriptor {
        _box.descriptor
    }
}

public extension NSSortDescriptor {
    // The base descriptor already carries its ascending order; use only the requested order here.
    convenience init<Root: NSObject>(_ sortDescriptor: Encore13::SortDescriptor<Root>) {
        let base = sortDescriptor._encoreBaseDescriptor
        self.init(key: base.key, ascending: sortDescriptor.order == .forward, selector: base.selector)
    }
}

public struct ComparableComparator<Compared>: SortComparator, Sendable where Compared: Comparable {
    public var order: SortOrder

    public init(order: SortOrder = .forward) {
        self.order = order
    }

    public func compare(_ lhs: Compared, _ rhs: Compared) -> ComparisonResult {
        let result: ComparisonResult
        if lhs < rhs {
            result = .orderedAscending
        } else if rhs < lhs {
            result = .orderedDescending
        } else {
            result = .orderedSame
        }
        return _encoreApplyOrder(result, order)
    }

    public static func == (a: ComparableComparator<Compared>, b: ComparableComparator<Compared>) -> Bool {
        a.order == b.order
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(order)
    }
}

// MARK: - String sorting

public extension String {
    struct StandardComparator: SortComparator, Codable, Sendable {
        public typealias Compared = String

        private enum Base: Int, Codable, Hashable, Sendable {
            case lexical
            case localized
            case localizedStandard
        }

        private var base: Base
        public var order: SortOrder

        private init(base: Base, order: SortOrder = .forward) {
            self.base = base
            self.order = order
        }

        public static var localizedStandard: String.Encore13::StandardComparator {
            String.Encore13::StandardComparator(base: .localizedStandard)
        }

        public static var localized: String.Encore13::StandardComparator {
            String.Encore13::StandardComparator(base: .localized)
        }

        public static var lexical: String.Encore13::StandardComparator {
            String.Encore13::StandardComparator(base: .lexical)
        }

        public init(_ base: String.Encore13::StandardComparator, order: SortOrder = .forward) {
            self.base = base.base
            self.order = order
        }

        public func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
            let result: ComparisonResult
            switch base {
            case .lexical:
                result = lhs.compare(rhs, options: [], range: nil, locale: nil)
            case .localized:
                result = lhs.localizedCompare(rhs)
            case .localizedStandard:
                result = lhs.localizedStandardCompare(rhs)
            }
            return _encoreApplyOrder(result, order)
        }

        public static func == (a: String.Encore13::StandardComparator, b: String.Encore13::StandardComparator) -> Bool {
            a.base == b.base && a.order == b.order
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(base)
            hasher.combine(order)
        }
    }
}

// MARK: - String localization

enum _EncoreLocalizationPiece: Equatable {
    case literal(String)
    case placeholder(String)
}

enum _EncoreLocalizationValue: Equatable {
    case string(String)
    case signed(Int64)
    case unsigned(UInt64)
    case float(Float)
    case double(Double)
}

public extension String {
    struct LocalizationValue: Equatable, ExpressibleByStringInterpolation {
        public typealias StringLiteralType = String
        public typealias ExtendedGraphemeClusterLiteralType = String
        public typealias UnicodeScalarLiteralType = String

        let _pieces: [_EncoreLocalizationPiece]
        let _arguments: [_EncoreLocalizationValue]

        public init(_ value: String) {
            self._pieces = [.literal(value)]
            self._arguments = []
        }

        public init(stringLiteral value: String) {
            self.init(value)
        }

        public init(stringInterpolation: StringInterpolation) {
            self._pieces = stringInterpolation._pieces
            self._arguments = stringInterpolation._arguments
        }

        public static func == (a: String.Encore13::LocalizationValue, b: String.Encore13::LocalizationValue) -> Bool {
            a._pieces == b._pieces && a._arguments == b._arguments
        }

        public struct StringInterpolation: StringInterpolationProtocol {
            public typealias StringLiteralType = String

            var _pieces: [_EncoreLocalizationPiece] = []
            var _arguments: [_EncoreLocalizationValue] = []

            public init(literalCapacity: Int, interpolationCount: Int) {}

            public mutating func appendLiteral(_ literal: String) {
                guard !literal.isEmpty else { return }
                _pieces.append(.literal(literal))
            }

            private mutating func _append(_ argument: _EncoreLocalizationValue, specifier: String) {
                _pieces.append(.placeholder(specifier))
                _arguments.append(argument)
            }

            private mutating func _appendValue(_ value: Any, specifier: String) {
                let argument: _EncoreLocalizationValue
                if let value = value as? String {
                    argument = .string(value)
                } else if let value = value as? Int8 {
                    argument = .signed(Int64(value))
                } else if let value = value as? Int16 {
                    argument = .signed(Int64(value))
                } else if let value = value as? Int32 {
                    argument = .signed(Int64(value))
                } else if let value = value as? Int {
                    argument = .signed(Int64(value))
                } else if let value = value as? Int64 {
                    argument = .signed(value)
                } else if let value = value as? UInt8 {
                    argument = .unsigned(UInt64(value))
                } else if let value = value as? UInt16 {
                    argument = .unsigned(UInt64(value))
                } else if let value = value as? UInt32 {
                    argument = .unsigned(UInt64(value))
                } else if let value = value as? UInt {
                    argument = .unsigned(UInt64(value))
                } else if let value = value as? UInt64 {
                    argument = .unsigned(value)
                } else if let value = value as? Float {
                    argument = .float(value)
                } else if let value = value as? Double {
                    argument = .double(value)
                } else {
                    argument = .string(String(describing: value))
                }
                _append(argument, specifier: specifier)
            }

            public mutating func appendInterpolation(_ string: String) {
                _append(.string(string), specifier: "%@")
            }

            public mutating func appendInterpolation(_ substring: Substring) {
                appendInterpolation(String(substring))
            }

            public mutating func appendInterpolation<Subject: NSObject>(_ subject: Subject) {
                _append(.string(String(describing: subject)), specifier: "%@")
            }

            public mutating func appendInterpolation<T>(_ object: T) {
                _append(.string(String(describing: object)), specifier: "%@")
            }

            public mutating func appendInterpolation(_ value: Int) {
                _append(.signed(Int64(value)), specifier: "%lld")
            }

            public mutating func appendInterpolation(_ value: Int8) {
                _append(.signed(Int64(value)), specifier: "%d")
            }

            public mutating func appendInterpolation(_ value: Int16) {
                _append(.signed(Int64(value)), specifier: "%d")
            }

            public mutating func appendInterpolation(_ value: Int32) {
                _append(.signed(Int64(value)), specifier: "%d")
            }

            public mutating func appendInterpolation(_ value: Int64) {
                _append(.signed(value), specifier: "%lld")
            }

            public mutating func appendInterpolation(_ value: UInt) {
                _append(.unsigned(UInt64(value)), specifier: "%llu")
            }

            public mutating func appendInterpolation(_ value: UInt8) {
                _append(.unsigned(UInt64(value)), specifier: "%u")
            }

            public mutating func appendInterpolation(_ value: UInt16) {
                _append(.unsigned(UInt64(value)), specifier: "%u")
            }

            public mutating func appendInterpolation(_ value: UInt32) {
                _append(.unsigned(UInt64(value)), specifier: "%u")
            }

            public mutating func appendInterpolation(_ value: UInt64) {
                _append(.unsigned(value), specifier: "%llu")
            }

            public mutating func appendInterpolation(_ value: Float) {
                _append(.float(value), specifier: "%f")
            }

            public mutating func appendInterpolation(_ value: Double) {
                _append(.double(value), specifier: "%lf")
            }

            public mutating func appendInterpolation<T>(_ value: T, specifier: String) {
                _appendValue(value, specifier: specifier)
            }
        }

        var _key: String {
            let escapePercent = !_arguments.isEmpty
            var result = ""
            for piece in _pieces {
                switch piece {
                case .literal(let text):
                    result += escapePercent ? text.replacingOccurrences(of: "%", with: "%%") : text
                case .placeholder(let specifier):
                    result += specifier
                }
            }
            return result
        }

        func _encoreLocalizedString(table: String?, bundle: Bundle?, locale: Locale) -> String {
            let target = bundle ?? Bundle.main
            let found = target.localizedString(forKey: _key, value: nil, table: table)
            if _arguments.isEmpty {
                return found
            }
            return _encoreFormat(found, locale: locale)
        }

        func _encoreFormat(_ template: String, locale: Locale) -> String {
            let chars = Array(template)
            var result = ""
            var index = 0
            var nextArgument = 0

            func digits(start: Int) -> (String, Int) {
                var cursor = start
                var text = ""
                while cursor < chars.count, let _ = Int(String(chars[cursor])) {
                    text.append(chars[cursor])
                    cursor += 1
                }
                return (text, cursor)
            }

            while index < chars.count {
                if chars[index] != "%" {
                    result.append(chars[index])
                    index += 1
                    continue
                }

                let specStart = index
                index += 1
                if index >= chars.count {
                    result.append("%")
                    break
                }
                if chars[index] == "%" {
                    result.append("%")
                    index += 1
                    continue
                }

                var argumentIndex: Int? = nil
                let (positionText, positionEnd) = digits(start: index)
                if !positionText.isEmpty, positionEnd < chars.count, chars[positionEnd] == "$" {
                    argumentIndex = Int(positionText).map { $0 - 1 }
                    index = positionEnd + 1
                }

                let flags: [Character] = ["-", "+", " ", "#", "0", "'"]
                while index < chars.count, flags.contains(chars[index]) {
                    index += 1
                }

                let (_, widthEnd) = digits(start: index)
                index = widthEnd

                var precision: Int? = nil
                if index < chars.count, chars[index] == "." {
                    index += 1
                    let (precisionText, precisionEnd) = digits(start: index)
                    precision = Int(precisionText)
                    index = precisionEnd
                }

                let lengthModifiers: [Character] = ["h", "l", "q", "L", "z", "t", "j"]
                while index < chars.count, lengthModifiers.contains(chars[index]) {
                    index += 1
                }

                guard index < chars.count else {
                    result += String(chars[specStart..<index])
                    break
                }
                let conversion = chars[index]
                index += 1

                let validConversions = Array("@dDiuUxXoOfFeEgGaAsScCp")
                guard validConversions.contains(conversion) else {
                    result += String(chars[specStart..<index])
                    continue
                }

                let selectedIndex: Int
                if let argumentIndex = argumentIndex {
                    selectedIndex = argumentIndex
                } else {
                    selectedIndex = nextArgument
                    nextArgument += 1
                }

                guard selectedIndex >= 0, selectedIndex < _arguments.count else {
                    result += String(chars[specStart..<index])
                    continue
                }

                result += _encoreRender(_arguments[selectedIndex], conversion: conversion, precision: precision, locale: locale)
            }
            return result
        }

        private func _encoreRender(_ argument: _EncoreLocalizationValue, conversion: Character, precision: Int?, locale: Locale) -> String {
            switch argument {
            case .string(let value):
                return value
            case .signed(let value):
                if conversion == "x" { return String(value, radix: 16) }
                if conversion == "X" { return String(value, radix: 16).uppercased() }
                if conversion == "o" { return String(value, radix: 8) }
                return _encoreFormatInteger(value, locale: locale)
            case .unsigned(let value):
                if conversion == "x" { return String(value, radix: 16) }
                if conversion == "X" { return String(value, radix: 16).uppercased() }
                if conversion == "o" { return String(value, radix: 8) }
                return _encoreFormatUnsigned(value, locale: locale)
            case .float(let value):
                return _encoreFormatDouble(Double(value), conversion: conversion, precision: precision, locale: locale)
            case .double(let value):
                return _encoreFormatDouble(value, conversion: conversion, precision: precision, locale: locale)
            }
        }

        private func _encoreFormatter(locale: Locale) -> NumberFormatter {
            let formatter = NumberFormatter()
            formatter.locale = locale
            formatter.numberStyle = .decimal
            formatter.usesGroupingSeparator = false
            return formatter
        }

        private func _encoreFormatInteger(_ value: Int64, locale: Locale) -> String {
            let formatter = _encoreFormatter(locale: locale)
            formatter.maximumFractionDigits = 0
            return formatter.string(from: value as NSNumber) ?? String(value)
        }

        private func _encoreFormatUnsigned(_ value: UInt64, locale: Locale) -> String {
            let formatter = _encoreFormatter(locale: locale)
            formatter.maximumFractionDigits = 0
            return formatter.string(from: value as NSNumber) ?? String(value)
        }

        private func _encoreFormatDouble(_ value: Double, conversion: Character, precision: Int?, locale: Locale) -> String {
            let formatter = _encoreFormatter(locale: locale)
            if conversion == "e" || conversion == "E" {
                formatter.numberStyle = .scientific
            }
            if let precision = precision {
                formatter.minimumFractionDigits = precision
                formatter.maximumFractionDigits = precision
            } else {
                formatter.minimumFractionDigits = 0
                formatter.maximumFractionDigits = 6
            }
            return formatter.string(from: value as NSNumber) ?? String(value)
        }
    }

    init(localized keyAndValue: String.Encore13::LocalizationValue,
         table: String? = nil,
         bundle: Bundle? = nil,
         locale: Locale = .current,
         comment: StaticString? = nil) {
        self = keyAndValue._encoreLocalizedString(table: table, bundle: bundle, locale: locale)
    }

    init(localized key: StaticString,
         defaultValue: String.Encore13::LocalizationValue,
         table: String? = nil,
         bundle: Bundle? = nil,
         locale: Locale = .current,
         comment: StaticString? = nil) {
        let target = bundle ?? Bundle.main
        let absent = "\u{1}"
        let found = target.localizedString(forKey: key.description, value: absent, table: table)
        if found == absent {
            if defaultValue._arguments.isEmpty {
                self = defaultValue._key
            } else {
                self = defaultValue._encoreFormat(defaultValue._key, locale: locale)
            }
        } else if defaultValue._arguments.isEmpty {
            self = found
        } else {
            self = defaultValue._encoreFormat(found, locale: locale)
        }
    }
}

// MARK: - Format configuration values

public enum NumberFormatStyleConfiguration {
    public typealias RoundingRule = FloatingPointRoundingRule

    public struct Grouping: Codable, Hashable, CustomStringConvertible, Sendable {
        private let raw: String

        private init(raw: String) {
            self.raw = raw
        }

        public static var automatic: Grouping { Grouping(raw: "automatic") }
        public static var never: Grouping { Grouping(raw: "never") }

        public var description: String { raw }
        internal var _encoreRaw: String { raw }
    }

    public struct Precision: Codable, Hashable, Sendable {
        private var values: [Int?]

        private init(values: [Int?]) {
            self.values = values
        }

        private static func _bounds<R: RangeExpression>(_ limits: R) -> (Int?, Int?) where R.Bound == Int {
            let range = limits.relative(to: 0..<Int.max)
            let lower = range.lowerBound
            let upper = range.upperBound == Int.max ? nil : range.upperBound - 1
            return (lower, upper)
        }

        public static func significantDigits<R>(_ limits: R) -> Precision where R: RangeExpression, R.Bound == Int {
            let (lower, upper) = _bounds(limits)
            return Precision(values: [0, lower, upper, nil, nil])
        }

        public static func significantDigits(_ digits: Int) -> Precision {
            Precision(values: [0, digits, digits, nil, nil])
        }

        public static func integerAndFractionLength<R1, R2>(integerLimits: R1, fractionLimits: R2) -> Precision where R1: RangeExpression, R2: RangeExpression, R1.Bound == Int, R2.Bound == Int {
            let (integerLower, integerUpper) = _bounds(integerLimits)
            let (fractionLower, fractionUpper) = _bounds(fractionLimits)
            return Precision(values: [1, integerLower, integerUpper, fractionLower, fractionUpper])
        }

        public static func integerAndFractionLength(integer: Int, fraction: Int) -> Precision {
            Precision(values: [1, integer, integer, fraction, fraction])
        }

        public static func integerLength<R>(_ limits: R) -> Precision where R: RangeExpression, R.Bound == Int {
            let (lower, upper) = _bounds(limits)
            return Precision(values: [2, lower, upper, nil, nil])
        }

        public static func integerLength(_ length: Int) -> Precision {
            Precision(values: [2, length, length, nil, nil])
        }

        public static func fractionLength<R>(_ limits: R) -> Precision where R: RangeExpression, R.Bound == Int {
            let (lower, upper) = _bounds(limits)
            return Precision(values: [3, nil, nil, lower, upper])
        }

        public static func fractionLength(_ length: Int) -> Precision {
            Precision(values: [3, nil, nil, length, length])
        }

        internal var _encoreValues: [Int?] { values }
    }

    public struct DecimalSeparatorDisplayStrategy: Codable, Hashable, CustomStringConvertible, Sendable {
        private let raw: String

        private init(raw: String) {
            self.raw = raw
        }

        public static var automatic: DecimalSeparatorDisplayStrategy { DecimalSeparatorDisplayStrategy(raw: "automatic") }
        public static var always: DecimalSeparatorDisplayStrategy { DecimalSeparatorDisplayStrategy(raw: "always") }

        public var description: String { raw }
        internal var _encoreRaw: String { raw }
    }

    public struct SignDisplayStrategy: Codable, Hashable, CustomStringConvertible, Sendable {
        private let raw: String

        private init(raw: String) {
            self.raw = raw
        }

        public static var automatic: SignDisplayStrategy { SignDisplayStrategy(raw: "automatic") }
        public static var never: SignDisplayStrategy { SignDisplayStrategy(raw: "never") }

        public static func always(includingZero: Bool = true) -> SignDisplayStrategy {
            SignDisplayStrategy(raw: includingZero ? "always" : "alwaysExceptZero")
        }

        public var description: String { raw }
        internal var _encoreRaw: String { raw }
    }

    public struct Notation: Codable, Hashable, CustomStringConvertible, Sendable {
        private let raw: String

        private init(raw: String) {
            self.raw = raw
        }

        public static var scientific: Notation { Notation(raw: "scientific") }
        public static var automatic: Notation { Notation(raw: "automatic") }
        public static var compactName: Notation { Notation(raw: "compactName") }

        public var description: String { raw }
        internal var _encoreRaw: String { raw }
    }
}

public struct MeasurementFormatUnitUsage<UnitType>: Codable, Hashable, Sendable where UnitType: Dimension {
    private let raw: String

    init(raw: String) {
        self.raw = raw
    }

    public static var general: MeasurementFormatUnitUsage<UnitType> { Self(raw: "general") }
    public static var asProvided: MeasurementFormatUnitUsage<UnitType> { Self(raw: "asProvided") }
    internal var _encoreRaw: String { raw }
}

extension MeasurementFormatUnitUsage where UnitType == UnitTemperature {
    public static var weather: MeasurementFormatUnitUsage<UnitType> { Self(raw: "weather") }
    public static var person: MeasurementFormatUnitUsage<UnitType> { Self(raw: "person") }
}

extension MeasurementFormatUnitUsage where UnitType == UnitLength {
    public static var person: MeasurementFormatUnitUsage<UnitType> { Self(raw: "person") }
    public static var road: MeasurementFormatUnitUsage<UnitType> { Self(raw: "road") }
    public static var personHeight: MeasurementFormatUnitUsage<UnitType> { Self(raw: "personHeight") }
    public static var visibility: MeasurementFormatUnitUsage<UnitType> { Self(raw: "visibility") }
    public static var focalLength: MeasurementFormatUnitUsage<UnitType> { Self(raw: "focalLength") }
    public static var rainfall: MeasurementFormatUnitUsage<UnitType> { Self(raw: "rainfall") }
    public static var snowfall: MeasurementFormatUnitUsage<UnitType> { Self(raw: "snowfall") }
}

extension MeasurementFormatUnitUsage where UnitType == UnitEnergy {
    public static var food: MeasurementFormatUnitUsage<UnitType> { Self(raw: "food") }
    public static var workout: MeasurementFormatUnitUsage<UnitType> { Self(raw: "workout") }
}

extension MeasurementFormatUnitUsage where UnitType == UnitMass {
    public static var personWeight: MeasurementFormatUnitUsage<UnitType> { Self(raw: "personWeight") }
}

extension MeasurementFormatUnitUsage where UnitType == UnitSpeed {
    public static var wind: MeasurementFormatUnitUsage<UnitType> { Self(raw: "wind") }
}

extension MeasurementFormatUnitUsage where UnitType == UnitPressure {
    public static var barometric: MeasurementFormatUnitUsage<UnitType> { Self(raw: "barometric") }
}

extension MeasurementFormatUnitUsage where UnitType == UnitVolume {
    public static var liquid: MeasurementFormatUnitUsage<UnitType> { Self(raw: "liquid") }
}
