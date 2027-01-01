// Use the installed CoreGlyphs catalogue. OS-specific names cannot be
// inferred by sorting a set of symbol aliases from an unrelated release.
import Foundation

private func symbolTable<T>(_ name: String, fallback: T) -> T {
    for path in ["/System/Library/CoreServices/CoreGlyphs.bundle",
                 "/System/Library/PrivateFrameworks/SFSymbols.framework"] {
        guard let resource = Bundle(path: path)?.url(forResource: name, withExtension: "plist"),
              let data = try? Data(contentsOf: resource, options: .mappedIfSafe),
              let value = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let table = value as? T else { continue }
        return table
    }
    return fallback
}

public let symbol_order: [String] = symbolTable("symbol_order", fallback: [])
public let private_symbol_order: [String] = symbolTable("private_symbol_order", fallback: [])
public let nofill_to_fill: [String: String] = symbolTable("nofill_to_fill", fallback: [:])
public let private_nofill_to_fill: [String: String] = symbolTable("private_nofill_to_fill", fallback: [:])

// Match against the actual device. In particular a missing 18/26 badge
// can have an unbadged symbol which was itself new in 17. Do not walk back
// to an older equivalent if the host already knows that closer base.
struct EncoreGlyphCatalog17 {
    let names: Set<String>
    let filled: [String: String]
    init(order: [String], filled: [String: String]) {
        self.names = Set(order)
        self.filled = filled
    }

    func closest(_ name: String, over baseline: String?) -> String? {
        guard !names.isEmpty, !names.contains(name) else { return nil }
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count > 1, !parts.contains(where: { $0.isEmpty }) else { return nil }
        let filledVariant = parts.last == "fill"
        let base = parts.firstIndex(of: "badge") ?? (parts.count - 1)
        let stem = parts.prefix(base).joined(separator: ".")
        // A renamed or localized alias is more precise than truncation.
        if let fallback = baseline, names.contains(fallback),
           !name.hasPrefix(fallback + ".") && !fallback.hasPrefix(stem + ".") { return nil }
        for end in stride(from: base, through: 1, by: -1) {
            let key = parts.prefix(end).joined(separator: ".")
            let variant = filledVariant ? (filled[key] ?? key + ".fill") : key
            let choice = names.contains(variant) ? variant : key
            if choice == baseline { return nil }
            if choice != name && names.contains(choice) { return choice }
        }
        return nil
    }
}

private let systemCatalog17 = EncoreGlyphCatalog17(order: symbol_order, filled: nofill_to_fill)
private let extraCatalog17 = EncoreGlyphCatalog17(order: private_symbol_order, filled: private_nofill_to_fill)

@_cdecl("encore_nearest_symbol17")
public func encoreNearestSymbol17(_ source: UnsafePointer<CChar>, _ hint: UnsafePointer<CChar>?) -> UnsafeMutableRawPointer? {
    guard let name = String(validatingUTF8: source) else { return nil }
    let baseline = hint.flatMap { String(validatingUTF8: $0) }
    // A failed request for a private symbol may use its own catalog.
    // Ordinary app names never resolve to a private-only symbol.
    let catalog = name.first == "_" ? extraCatalog17 : systemCatalog17
    guard let match = catalog.closest(name, over: baseline) else { return nil }
    return Unmanaged.passRetained(match as NSString).toOpaque()
}
