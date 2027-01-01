// Foundation seam: iOS 16's LocalizedStringResource on top of iOS 15.6 String(localized:).
import Foundation

public struct LocalizedStringResource: Sendable {
    public enum BundleDescription: Sendable {
        case main
        case forClass(AnyClass)
        case atURL(URL)
    }

    public var key: String
    public var defaultValue: String.LocalizationValue
    public var table: String?
    public var locale: Locale
    public var bundle: BundleDescription

    public init(stringLiteral value: String) {
        key = value
        defaultValue = String.LocalizationValue(value)
        table = nil
        locale = .current
        bundle = .main
    }

    public init(stringInterpolation: String.LocalizationValue.StringInterpolation) {
        self.init(String.LocalizationValue(stringInterpolation: stringInterpolation))
    }

    public init(key: String) {
        self.init(stringLiteral: key)
    }

    public init(_ keyAndValue: String.LocalizationValue, table: String? = nil, locale: Locale = .current,
                bundle: BundleDescription = .main, comment: StaticString? = nil) {
        key = _encoreKey(keyAndValue)
        defaultValue = keyAndValue
        self.table = table
        self.locale = locale
        self.bundle = bundle
    }

    public init(_ key: StaticString, defaultValue: String.LocalizationValue, table: String? = nil,
                locale: Locale = .current, bundle: BundleDescription = .main, comment: StaticString? = nil) {
        self.key = key.description
        self.defaultValue = defaultValue
        self.table = table
        self.locale = locale
        self.bundle = bundle
    }
}

// The parts of a LocalizationValue, which iOS 15 keeps to itself: the key and what is put into it.
private func _encoreKey(_ value: String.LocalizationValue) -> String {
    Mirror(reflecting: value).descendant("key") as? String ?? String(localized: value)
}
private func _encoreArguments(_ value: String.LocalizationValue) -> [any CVarArg] {
    guard let all = Mirror(reflecting: value).descendant("arguments") else { return [] }
    return Mirror(reflecting: all).children.map { argument in
        guard let storage = Mirror(reflecting: argument.value).descendant("storage"), let payload = Mirror(reflecting: storage).children.first?.value else { return "" }
        if let plain = payload as? any CVarArg { return plain }
        let inner = Mirror(reflecting: payload).descendant("value") ?? payload
        return (inner as? any CVarArg) ?? String(describing: inner)
    }
}

extension LocalizedStringResource {
    var _encoreBundle: Bundle {
        switch bundle {
        case .main: return .main
        case .forClass(let type): return Bundle(for: type)
        case .atURL(let url): return Bundle(url: url) ?? .main
        }
    }
}

// Written down as the text it stands for in the language of the moment, and where it came from.
extension LocalizedStringResource: Codable {
    private enum Keys: String, CodingKey { case key, text, table, locale }
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        self.init(stringLiteral: try values.decode(String.self, forKey: .key))
        defaultValue = String.LocalizationValue(try values.decode(String.self, forKey: .text))
        table = try values.decodeIfPresent(String.self, forKey: .table)
        locale = try values.decode(Locale.self, forKey: .locale)
    }
    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: Keys.self)
        try values.encode(key, forKey: .key)
        try values.encode(String(localized: self), forKey: .text)
        try values.encodeIfPresent(table, forKey: .table)
        try values.encode(locale, forKey: .locale)
    }
}

extension LocalizedStringResource: Equatable, ExpressibleByStringInterpolation, CustomLocalizedStringResourceConvertible {
    public typealias StringInterpolation = String.LocalizationValue.StringInterpolation
    public static func == (a: LocalizedStringResource, b: LocalizedStringResource) -> Bool {
        a.key == b.key && a.defaultValue == b.defaultValue && a.table == b.table && a.locale == b.locale && a._encoreBundle == b._encoreBundle
    }
    public var localizedStringResource: LocalizedStringResource { self }
}

public protocol CustomLocalizedStringResourceConvertible {
    var localizedStringResource: LocalizedStringResource { get }
}

extension String {
    public init(localized resource: LocalizedStringResource) {
        let bundle = resource._encoreBundle
        if _encoreKey(resource.defaultValue) == resource.key {
            self = String(localized: resource.defaultValue, table: resource.table, bundle: bundle, locale: resource.locale)
            return
        }
        // A key of its own, and another text for when no translation has it.
        let none = "\u{1}", found = bundle.localizedString(forKey: resource.key, value: none, table: resource.table)
        if found == none {
            self = String(localized: resource.defaultValue, table: resource.table, bundle: bundle, locale: resource.locale)
        } else {
            let arguments = _encoreArguments(resource.defaultValue)
            self = arguments.isEmpty ? found : String(format: found, locale: resource.locale, arguments: arguments)
        }
    }
}
extension AttributedString {
    public init(localized resource: LocalizedStringResource) { self.init(String(localized: resource)) }
}
extension String.LocalizationValue.StringInterpolation {
    public mutating func appendInterpolation<T: CustomLocalizedStringResourceConvertible>(_ value: T) { appendInterpolation(String(localized: value.localizedStringResource)) }
}
