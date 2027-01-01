// Apple's language model on the device (iOS 26). An app for iOS 26 asks for it without asking whether the framework is there (Moss & Stone, issue 215): the
// honest answer is the one of an iPhone without Apple Intelligence, which every such app has to know. What still asks a session gets an error.
extension SystemLanguageModel {
    final public var availability: SystemLanguageModel.Availability { .unavailable(.deviceNotEligible) }
    final public var isAvailable: Bool { false }
}
extension SystemLanguageModel.Availability {
    public static func == (a: SystemLanguageModel.Availability, b: SystemLanguageModel.Availability) -> Bool {
        switch (a, b) {
        case (.available, .available): true
        case (.unavailable(let x), .unavailable(let y)): x == y
        default: false
        }
    }
}
extension SystemLanguageModel.Availability.UnavailableReason {
    private var number: Int { switch self { case .deviceNotEligible: 0; case .appleIntelligenceNotEnabled: 1; default: 2 } }
    public static func == (a: SystemLanguageModel.Availability.UnavailableReason, b: SystemLanguageModel.Availability.UnavailableReason) -> Bool { a.number == b.number }
    public func hash(into hasher: inout Hasher) { hasher.combine(number) }
    public var hashValue: Int { number.hashValue }
}
extension PrivateCloudComputeLanguageModel {
    final public var availability: PrivateCloudComputeLanguageModel.Availability { .unavailable(.deviceNotEligible) }
    final public var isAvailable: Bool { false }
}
extension PrivateCloudComputeLanguageModel.Availability {
    public static func == (a: PrivateCloudComputeLanguageModel.Availability, b: PrivateCloudComputeLanguageModel.Availability) -> Bool {
        switch (a, b) {
        case (.available, .available): true
        case (.unavailable(let x), .unavailable(let y)): x == y
        default: false
        }
    }
}
extension PrivateCloudComputeLanguageModel.Availability.UnavailableReason {
    private var isNotReady: Bool { if case .deviceNotEligible = self { false } else { true } }
    public static func == (a: PrivateCloudComputeLanguageModel.Availability.UnavailableReason, b: PrivateCloudComputeLanguageModel.Availability.UnavailableReason) -> Bool { a.isNotReady == b.isNotReady }
    public func hash(into hasher: inout Hasher) { hasher.combine(isNotReady) }
    public var hashValue: Int { isNotReady.hashValue }
}
