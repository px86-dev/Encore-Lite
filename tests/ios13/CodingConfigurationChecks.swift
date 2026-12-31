import Foundation

struct DynamicKey: CodingKey {
    var stringValue: String
    var intValue: Int? = nil

    init(_ string: String) {
        self.stringValue = string
    }

    init?(stringValue: String) {
        self.stringValue = stringValue
    }

    init?(intValue: Int) {
        return nil
    }
}

struct Document: CodableWithConfiguration {
    struct Configuration: Equatable {
        var keyPrefix: String
        var defaultRevision: Int
    }

    var title: String
    var body: String
    var revision: Int

    init(title: String, body: String, revision: Int) {
        self.title = title
        self.body = body
        self.revision = revision
    }

    func encode(to encoder: Encoder, configuration: Configuration) throws {
        var container = encoder.container(keyedBy: DynamicKey.self)
        try container.encode(title, forKey: DynamicKey(configuration.keyPrefix + "title"))
        try container.encode(body, forKey: DynamicKey(configuration.keyPrefix + "body"))
        try container.encode(revision, forKey: DynamicKey(configuration.keyPrefix + "revision"))
    }

    init(from decoder: Decoder, configuration: Configuration) throws {
        let container = try decoder.container(keyedBy: DynamicKey.self)
        self.title = try container.decode(String.self, forKey: DynamicKey(configuration.keyPrefix + "title"))
        self.body = try container.decode(String.self, forKey: DynamicKey(configuration.keyPrefix + "body"))
        self.revision = try container.decodeIfPresent(Int.self, forKey: DynamicKey(configuration.keyPrefix + "revision"))
            ?? configuration.defaultRevision
    }
}

extension Document: EncodingConfigurationProviding {
    static var encodingConfiguration: Configuration {
        Configuration(keyPrefix: "enc.", defaultRevision: 3)
    }
}

extension Document: DecodingConfigurationProviding {
    static var decodingConfiguration: Configuration {
        Configuration(keyPrefix: "enc.", defaultRevision: 3)
    }
}

// Uses distinct encoding and decoding configuration types to check the typealiases stay independent.
struct TaggedInt: CodableWithConfiguration {
    typealias EncodingConfiguration = Int
    typealias DecodingConfiguration = Bool

    var value: Int
    init(value: Int) { self.value = value }

    func encode(to encoder: Encoder, configuration: Int) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value + configuration)
    }

    init(from decoder: Decoder, configuration: Bool) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(Int.self)
        self.value = configuration ? -raw : raw
    }
}

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fatalError("CHECK FAILED: \(message)")
    }
}

/// Applies an encoding configuration to a value so a stock encoder can encode it.
public struct ConfiguredEncoding<Value: EncodableWithConfiguration>: Encodable {
    public var value: Value
    public var configuration: Value.EncodingConfiguration

    public init(_ value: Value, configuration: Value.EncodingConfiguration) {
        self.value = value
        self.configuration = configuration
    }

    public func encode(to encoder: Encoder) throws {
        try value.encode(to: encoder, configuration: configuration)
    }
}

private let configurationKey = CodingUserInfoKey(rawValue: "encore.configuration")!

private struct ConfiguredDecoding<Value: DecodableWithConfiguration>: Decodable {
    let value: Value
    init(from decoder: Decoder) throws {
        guard let config = decoder.userInfo[configurationKey] as? Value.DecodingConfiguration else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Missing configuration"))
        }
        value = try Value(from: decoder, configuration: config)
    }
}

func configuredEncode<Value: EncodableWithConfiguration>(
    _ value: Value,
    configuration: Value.EncodingConfiguration
) throws -> Data {
    try JSONEncoder().encode(ConfiguredEncoding(value, configuration: configuration))
}

func configuredDecode<Value: DecodableWithConfiguration>(
    _ type: Value.Type,
    from data: Data,
    configuration: Value.DecodingConfiguration
) throws -> Value {
    let decoder = JSONDecoder()
    decoder.userInfo[configurationKey] = configuration
    return try decoder.decode(ConfiguredDecoding<Value>.self, from: data).value
}

func roundTrip<Value: CodableWithConfiguration>(
    _ value: Value,
    encoding: Value.EncodingConfiguration,
    decoding: Value.DecodingConfiguration
) throws -> Value {
    let data = try configuredEncode(value, configuration: encoding)
    return try configuredDecode(Value.self, from: data, configuration: decoding)
}

func expectThrows(_ message: String, _ body: () throws -> Void) {
    do {
        try body()
        fatalError("CHECK FAILED: expected error for \(message)")
    } catch {
        // Expected.
    }
}

@main
struct CodingConfigurationChecks {
    static func main() throws {
        let document = Document(title: "Hello", body: "World", revision: 7)
        let v2 = Document.Configuration(keyPrefix: "v2.", defaultRevision: 99)
        let data = try configuredEncode(document, configuration: v2)

        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        check(object?["v2.title"] as? String == "Hello", "encoding uses configured key prefix")
        check(object?["v2.body"] as? String == "World", "encoding writes body under configured key")
        check(object?["v2.revision"] as? Int == 7, "encoding writes revision under configured key")
        check(object?["title"] == nil, "unprefixed key is absent")

        let decoded = try configuredDecode(Document.self, from: data, configuration: v2)
        check(decoded.title == document.title, "roundtrip preserves title")
        check(decoded.body == document.body, "roundtrip preserves body")
        check(decoded.revision == document.revision, "roundtrip preserves revision")

        let missingRevision = Data(#"{"x.title":"Only","x.body":"Body"}"#.utf8)
        let fallback = try configuredDecode(
            Document.self,
            from: missingRevision,
            configuration: Document.Configuration(keyPrefix: "x.", defaultRevision: 11)
        )
        check(fallback.revision == 11, "decoding applies configured default revision")
        check(fallback.title == "Only" && fallback.body == "Body", "decoding reads configured keys")

        expectThrows("wrong decode key prefix") {
            _ = try configuredDecode(Document.self, from: data, configuration: Document.Configuration(keyPrefix: "v1.", defaultRevision: 0))
        }

        let defaultData = try configuredEncode(document, configuration: Document.encodingConfiguration)
        let defaultDecoded = try configuredDecode(
            Document.self,
            from: defaultData,
            configuration: Document.decodingConfiguration
        )
        check(defaultDecoded.title == document.title, "provider configurations roundtrip")

        let tagged = try roundTrip(TaggedInt(value: 10), encoding: 5, decoding: false)
        check(tagged.value == 15, "upstream configuration applies on encode")

        let tagData = try configuredEncode(TaggedInt(value: 10), configuration: 5)
        let inverted = try configuredDecode(TaggedInt.self, from: tagData, configuration: true)
        check(inverted.value == -15, "distinct decoding configuration applies on decode")
        check(String(data: tagData, encoding: .utf8) == "15", "single value encodes transformed integer")

        print("CodingConfigurationChecks passed")
    }
}
