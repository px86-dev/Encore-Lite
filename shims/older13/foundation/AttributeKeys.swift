import Foundation

public protocol AttributedStringKey : SendableMetatype {
    associatedtype Value : Hashable
    static var name: String { get }
}

extension AttributedStringKey {
    public var description: String {
        Self.name
    }
}

public protocol EncodableAttributedStringKey : AttributedStringKey {
    static func encode(_ value: Self.Value, to encoder: Encoder) throws
}

public protocol DecodableAttributedStringKey : AttributedStringKey {
    static func decode(from decoder: Decoder) throws -> Self.Value
}

public typealias CodableAttributedStringKey = DecodableAttributedStringKey & EncodableAttributedStringKey

extension EncodableAttributedStringKey where Self.Value : Encodable {
    public static func encode(_ value: Self.Value, to encoder: Encoder) throws {
        try value.encode(to: encoder)
    }
}

extension DecodableAttributedStringKey where Self.Value : Decodable {
    public static func decode(from decoder: Decoder) throws -> Self.Value {
        try Self.Value(from: decoder)
    }
}

public protocol MarkdownDecodableAttributedStringKey : AttributedStringKey {
    static func decodeMarkdown(from decoder: Decoder) throws -> Self.Value
    static var markdownName: String { get }
}

extension MarkdownDecodableAttributedStringKey {
    public static var markdownName: String {
        Self.name
    }
}

extension MarkdownDecodableAttributedStringKey where Self : DecodableAttributedStringKey {
    public static func decodeMarkdown(from decoder: Decoder) throws -> Self.Value {
        try decode(from: decoder)
    }
}

public protocol ObjectiveCConvertibleAttributedStringKey : AttributedStringKey {
    associatedtype ObjectiveCValue : NSObject
    static func objectiveCValue(for value: Self.Value) throws -> Self.ObjectiveCValue
    static func value(for object: Self.ObjectiveCValue) throws -> Self.Value
}

extension ObjectiveCConvertibleAttributedStringKey where Self.ObjectiveCValue == NSNumber, Self.Value : RawRepresentable, Self.Value.RawValue == Int {
    public static func objectiveCValue(for value: Self.Value) throws -> Self.ObjectiveCValue {
        NSNumber(value: value.rawValue)
    }

    public static func value(for object: Self.ObjectiveCValue) throws -> Self.Value {
        guard let value = Self.Value(rawValue: object.intValue) else {
            throw CocoaError(.coderReadCorrupt)
        }
        return value
    }
}

extension ObjectiveCConvertibleAttributedStringKey where Self.ObjectiveCValue == NSString, Self.Value : RawRepresentable, Self.Value.RawValue == String {
    public static func objectiveCValue(for value: Self.Value) throws -> Self.ObjectiveCValue {
        value.rawValue as NSString
    }

    public static func value(for object: Self.ObjectiveCValue) throws -> Self.Value {
        guard let value = Self.Value(rawValue: object as String) else {
            throw CocoaError(.coderReadCorrupt)
        }
        return value
    }
}

public struct AttributeScopeCodableConfiguration : Sendable {}

public protocol AttributeScope : DecodingConfigurationProviding, EncodingConfigurationProviding, SendableMetatype {
    static var decodingConfiguration: AttributeScopeCodableConfiguration { get }
    static var encodingConfiguration: AttributeScopeCodableConfiguration { get }
}

extension AttributeScope {
    public static var encodingConfiguration: AttributeScopeCodableConfiguration {
        AttributeScopeCodableConfiguration()
    }

    public static var decodingConfiguration: AttributeScopeCodableConfiguration {
        AttributeScopeCodableConfiguration()
    }
}

@frozen public enum AttributeScopes {}

extension AttributeScopes {
    public var foundation: FoundationAttributes.Type {
        FoundationAttributes.self
    }

    public struct FoundationAttributes : AttributeScope {
        public let dateField: DateFieldAttribute
        public typealias DecodingConfiguration = AttributeScopeCodableConfiguration
        public typealias EncodingConfiguration = AttributeScopeCodableConfiguration
    }
}

extension AttributeScopes.FoundationAttributes {
    @frozen public enum DateFieldAttribute : CodableAttributedStringKey {
        public enum Field : Hashable, Codable, Sendable {
            case era
            case year
            case relatedGregorianYear
            case quarter
            case month
            case weekOfYear
            case weekOfMonth
            case weekday
            case weekdayOrdinal
            case day
            case dayOfYear
            case amPM
            case hour
            case minute
            case second
            case secondFraction
            case timeZone
        }

        public static let name: String = "NSDateField"
        public typealias Value = Field
    }
}

public struct Morphology : Sendable {
    public init() {
        grammaticalGender = nil
        partOfSpeech = nil
        number = nil
    }

    public enum GrammaticalGender : Int, Hashable, Sendable {
        case feminine
        case masculine
        case neuter
    }

    public var grammaticalGender: GrammaticalGender?

    public enum PartOfSpeech : Int, Hashable, Sendable {
        case determiner
        case pronoun
        case letter
        case adverb
        case particle
        case adjective
        case adposition
        case verb
        case noun
        case conjunction
        case numeral
        case interjection
        case preposition
        case abbreviation
    }

    public var partOfSpeech: PartOfSpeech?

    public enum GrammaticalNumber : Int, Hashable, Sendable {
        case singular
        case zero
        case plural
        case pluralTwo
        case pluralFew
        case pluralMany
    }

    public var number: GrammaticalNumber?
}

extension Morphology : Hashable {}

extension Morphology : Codable {}

extension Morphology.GrammaticalGender : Codable {}

extension Morphology.PartOfSpeech : Codable {}

extension Morphology.GrammaticalNumber : Codable {}
