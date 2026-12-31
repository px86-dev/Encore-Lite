// NaturalLanguage Swift overlay method missing on iOS 13.1.
// Module EncoreNL13, module-abi-name NaturalLanguage.
import Foundation
import NaturalLanguage

extension NLTagger {
    @_silgen_name("$sSo8NLTaggerC15NaturalLanguageE13tagHypotheses2at4unit6scheme12maximumCountSDySSSdG_SnySS5IndexVGtAK_So11NLTokenUnitVSo11NLTagSchemeaSitF")
    public func _encoreTagHypotheses(
        at index: String.Index,
        unit: NLTokenUnit,
        scheme: NLTagScheme,
        maximumCount: Int
    ) -> ([String: Double], Range<String.Index>) {
        guard let text = self.string else {
            return ([:], index..<index)
        }
        let (tag, range) = self.tag(at: index, unit: unit, scheme: scheme)
        guard let tag = tag, maximumCount > 0 else {
            return ([:], range)
        }
        _ = text
        return ([tag.rawValue: 1.0], range)
    }
}
