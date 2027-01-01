import Foundation

@main
enum CatalogTests17 {
    static func main() {
        let catalog = EncoreGlyphCatalog17(order: ["cloud", "cloud.sun", "book", "book.closed", "book.closed.fill", "mic"],
                                           filled: ["book.closed": "book.closed.fill"])
        precondition(catalog.closest("cloud.sun", over: "cloud") == nil)
        precondition(catalog.closest("cloud.sun.badge.checkmark", over: "cloud") == "cloud.sun")
        precondition(catalog.closest("book.closed.badge.plus.fill", over: "book") == "book.closed.fill")
        precondition(catalog.closest("microphone", over: "mic") == nil)
        precondition(catalog.closest("book.unknown", over: "book") == nil)
        precondition(catalog.closest("bogus.shape", over: nil) == nil)
        precondition(catalog.closest("book..fill", over: "book") == nil)
        precondition(EncoreGlyphCatalog17(order: [], filled: [:]).closest("book.fill", over: nil) == nil)
        print("Installed symbol preference, known variants, aliases and missing catalogs passed")
    }
}
