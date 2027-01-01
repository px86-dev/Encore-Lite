// iOS 17.0 has no programmable translation service. Give tasks a real
// cancellable session so the caller's failure and cleanup paths can run.
import Foundation

public struct TranslationError: LocalizedError {
    private let reason: String
    public static let unsupportedLanguagePairing = TranslationError(reason: "Translation is not available on this system.")
    public var errorDescription: String? { reason }
}

public class LanguageAvailability {
    public enum Status: Equatable, Hashable, Sendable {
        case installed
        case supported
        case unsupported
    }

    public let preferredStrategy: TranslationSession.Strategy
    public init() { preferredStrategy = .lowLatency }
    public init(preferredStrategy: TranslationSession.Strategy) { self.preferredStrategy = preferredStrategy }
    public func status(for text: String, to target: Locale.Language?) async throws -> Status {
        try Task.checkCancellation()
        return .unsupported
    }
    public var supportedLanguages: [Locale.Language] { get async { [] } }
    public func status(from source: Locale.Language, to target: Locale.Language?) async -> Status { .unsupported }
}

public class TranslationSession {
    public struct Strategy: Equatable {
        private let quality: Bool
        public static let lowLatency = Strategy(quality: false)
        public static let highFidelity = Strategy(quality: true)
    }
    public struct Configuration: Equatable {
        public var preferredStrategy: Strategy = .lowLatency
        public init(source: Locale.Language?, target: Locale.Language?, preferredStrategy: Strategy) {
            self.init(source: source, target: target)
            self.preferredStrategy = preferredStrategy
        }
        public var source: Locale.Language?
        public var target: Locale.Language?
        public private(set) var version: Int = 0
        public init(source: Locale.Language? = nil, target: Locale.Language? = nil) {
            self.source = source
            self.target = target
        }
        public mutating func invalidate() { version += 1 }
    }

    public struct Request {
        public var sourceText: String
        public var clientIdentifier: String?
        public init(sourceText: String, clientIdentifier: String? = nil) {
            self.sourceText = sourceText
            self.clientIdentifier = clientIdentifier
        }
    }

    public struct Response: Sendable {
        public let sourceLanguage: Locale.Language
        public let targetLanguage: Locale.Language
        public let sourceText: String
        public let targetText: String
        public let clientIdentifier: String?
        public init(sourceLanguage: Locale.Language, targetLanguage: Locale.Language, sourceText: String,
                    targetText: String, clientIdentifier: String? = nil) {
            self.sourceLanguage = sourceLanguage
            self.targetLanguage = targetLanguage
            self.sourceText = sourceText
            self.targetText = targetText
            self.clientIdentifier = clientIdentifier
        }
    }

    public let preferredStrategy: Strategy
    private let lock = NSLock()
    private var cancelled = false
    public var isReady: Bool { get async { false } }
    public var canRequestDownloads: Bool { false }
    public final let sourceLanguage: Locale.Language?
    public final let targetLanguage: Locale.Language?
    init(_ config: Configuration) {
        preferredStrategy = config.preferredStrategy
        sourceLanguage = config.source
        targetLanguage = config.target
    }
    public convenience init(installedSource source: Locale.Language, target: Locale.Language?, preferredStrategy: Strategy) {
        self.init(Configuration(source: source, target: target, preferredStrategy: preferredStrategy))
    }
    public convenience init(installedSource source: Locale.Language, target: Locale.Language?) { self.init(Configuration(source: source, target: target)) }
    public func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
    private func check() throws {
        try Task.checkCancellation()
        lock.lock()
        defer { lock.unlock() }
        if cancelled { throw CancellationError() }
    }
    public func translations(from batch: [Request]) async throws -> [Response] {
        try check()
        if batch.isEmpty { return [] }
        throw TranslationError.unsupportedLanguagePairing
    }
    public func translate(_ string: String) async throws -> Response {
        try check()
        throw TranslationError.unsupportedLanguagePairing
    }
    public func translate(_ string: AttributedString) async throws -> Response {
        try check()
        throw TranslationError.unsupportedLanguagePairing
    }
    public func prepareTranslation() async throws {
        try check()
        throw TranslationError.unsupportedLanguagePairing
    }
}

@_silgen_name("encore_translation_session17")
public func makeSession17(_ configuration: TranslationSession.Configuration) -> TranslationSession {
    TranslationSession(configuration)
}
