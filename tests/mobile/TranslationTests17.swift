import Foundation
@main struct TranslationChecks {
    static func main() async throws {
        let target = Locale.Language(identifier: "en")
        var config = TranslationSession.Configuration(source: nil, target: target, preferredStrategy: .highFidelity)
        let original = config
        config.invalidate()
        precondition(config != original)
        let session = makeSession17(config)
        precondition(session.targetLanguage == target && session.preferredStrategy == .highFidelity)
        let empty = try await session.translations(from: [])
        precondition(empty.isEmpty)
        do { _ = try await session.translate("sample"); fatalError() }
        catch is TranslationError {}
        session.cancel()
        do { try await session.prepareTranslation(); fatalError() }
        catch is CancellationError {}
        print("Translation configuration, unavailable service and cancellation verified")
    }
}
