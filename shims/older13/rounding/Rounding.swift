// Standalone module EncoreRounding (ABI Foundation): iOS 15's Codable conformance for rounding rules.

extension FloatingPointRoundingRule: @retroactive Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue = try container.decode(Int.self)
        switch rawValue {
        case 0: self = .toNearestOrAwayFromZero
        case 1: self = .toNearestOrEven
        case 2: self = .up
        case 3: self = .down
        case 4: self = .towardZero
        case 5: self = .awayFromZero
        default:
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid FloatingPointRoundingRule raw value: \(rawValue)"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .toNearestOrAwayFromZero: try container.encode(0)
        case .toNearestOrEven: try container.encode(1)
        case .up: try container.encode(2)
        case .down: try container.encode(3)
        case .towardZero: try container.encode(4)
        case .awayFromZero: try container.encode(5)
        @unknown default:
            throw EncodingError.invalidValue(self, .init(codingPath: encoder.codingPath,
                                                         debugDescription: "Unknown rounding rule"))
        }
    }
}
