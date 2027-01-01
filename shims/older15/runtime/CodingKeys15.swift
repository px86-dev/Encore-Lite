// Swift.CodingKeyRepresentable (iOS 15.4) for iOS 15.0 to 15.3, after swift-6.4.2 stdlib/public/core/Codable.swift.
//
// It lets the keys of a dictionary be a type of the program's own, such as Tagged<UserID, String>. The dictionary then is an object in JSON,
// as with keys that are plain strings. An older dictionary does not ask and wants a list of keys and values: ChatGPT could not read the
// account from its server's answer ("Couldn't complete account setup", issues 220, 277 and 289), while iOS 15.4 can.
// CodingKeys15.c puts the two functions below in the place of the system's.

struct EncoreDictionaryKey: CodingKey {
    let stringValue: String
    let intValue: Int?
    init(stringValue: String) { (self.stringValue, intValue) = (stringValue, Int(stringValue)) }
    init(intValue: Int) { (stringValue, self.intValue) = ("\(intValue)", intValue) }
    init(codingKey: any CodingKey) { (stringValue, intValue) = (codingKey.stringValue, codingKey.intValue) }
}

public protocol CodingKeyRepresentable {
    var codingKey: any CodingKey { get }
    init?<T: CodingKey>(codingKey: T)
}
extension RawRepresentable where Self: EncoreCodingKeys15.CodingKeyRepresentable, RawValue == String {
    public var codingKey: any CodingKey { EncoreDictionaryKey(stringValue: rawValue) }
    public init?<T: CodingKey>(codingKey: T) { self.init(rawValue: codingKey.stringValue) }
}
extension RawRepresentable where Self: EncoreCodingKeys15.CodingKeyRepresentable, RawValue == Int {
    public var codingKey: any CodingKey { EncoreDictionaryKey(intValue: rawValue) }
    public init?<T: CodingKey>(codingKey: T) {
        guard let value = codingKey.intValue else { return nil }
        self.init(rawValue: value)
    }
}
extension Int: EncoreCodingKeys15.CodingKeyRepresentable {
    public var codingKey: any CodingKey { EncoreDictionaryKey(intValue: self) }
    public init?<T: CodingKey>(codingKey: T) {
        guard let value = codingKey.intValue else { return nil }
        self = value
    }
}
extension String: EncoreCodingKeys15.CodingKeyRepresentable {
    public var codingKey: any CodingKey { EncoreDictionaryKey(stringValue: self) }
    public init?<T: CodingKey>(codingKey: T) { self = codingKey.stringValue }
}

extension Dictionary where Key: Encodable, Value: Encodable {
    @_silgen_name("encoreOriginalDictionaryEncode") func originalEncode(to encoder: any Encoder) throws
    @_silgen_name("encoreDictionaryEncode") public func encoreEncode(to encoder: any Encoder) throws {
        guard Key.self != String.self, Key.self != Int.self, Key.self is any EncoreCodingKeys15.CodingKeyRepresentable.Type else { return try originalEncode(to: encoder) }
        var container = encoder.container(keyedBy: EncoreDictionaryKey.self)
        for (key, value) in self {
            try container.encode(value, forKey: EncoreDictionaryKey(codingKey: (key as! any EncoreCodingKeys15.CodingKeyRepresentable).codingKey))
        }
    }
}
extension Dictionary where Key: Decodable, Value: Decodable {
    @_silgen_name("encoreOriginalDictionaryDecode") init(originalFrom decoder: any Decoder) throws
    @_silgen_name("encoreDictionaryDecode") public init(encoreFrom decoder: any Decoder) throws {
        guard Key.self != String.self, Key.self != Int.self, let keyType = Key.self as? any EncoreCodingKeys15.CodingKeyRepresentable.Type else {
            try self.init(originalFrom: decoder)
            return
        }
        self.init()
        let container = try decoder.container(keyedBy: EncoreDictionaryKey.self)
        for codingKey in container.allKeys {
            guard let key = keyType.init(codingKey: codingKey) as? Key else {
                throw DecodingError.dataCorruptedError(forKey: codingKey, in: container, debugDescription: "Could not convert key to type \(Key.self)")
            }
            self[key] = try container.decode(Value.self, forKey: codingKey)
        }
    }
}
