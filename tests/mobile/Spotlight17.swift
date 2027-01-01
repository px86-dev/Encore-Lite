// Compile with the actual adapter and a recording index. Nothing reaches a
// system search service, a local database or a test user's private index.
import Foundation

public protocol EntityIdentifierConvertible {
    var entityIdentifierString: String { get }
}
extension String: EntityIdentifierConvertible {
    public var entityIdentifierString: String { self }
}
public protocol AppEntity: Identifiable where ID: EntityIdentifierConvertible {}

public final class CSSearchableItemAttributeSet: NSObject, NSCopying {
    public var title: String
    public var rankingHint: NSNumber?
    init(_ title: String) { self.title = title }
    public func copy(with zone: NSZone? = nil) -> Any {
        let clone = CSSearchableItemAttributeSet(title)
        clone.rankingHint = rankingHint
        return clone
    }
}
public struct CSSearchableItem {
    let uniqueIdentifier, domainIdentifier: String
    let attributeSet: CSSearchableItemAttributeSet
}
private enum IndexFailure: Error { case failed }
public final class CSSearchableIndex {
    var items: [String: CSSearchableItem] = [:]
    var rejectDeletion = false
    static var available = true
    static func isIndexingAvailable() -> Bool { available }
    func indexSearchableItems(_ values: [CSSearchableItem]) async throws {
        for item in values { items[item.uniqueIdentifier] = item }
    }
    func deleteSearchableItems(withIdentifiers ids: [String]) async throws {
        if rejectDeletion { throw IndexFailure.failed }
        for key in ids { items[key] = nil }
    }
    func deleteSearchableItems(withDomainIdentifiers ids: [String]) async throws {
        items = items.filter { !ids.contains($0.value.domainIdentifier) }
    }
}

private struct Book: IndexedEntity {
    let id: String
    var hideInSpotlight = false
    var fields = CSSearchableItemAttributeSet("Book")
    var attributeSet: CSSearchableItemAttributeSet {
        precondition(!hideInSpotlight)
        return fields
    }
}
private struct Note: IndexedEntity {
    let id: String
    var attributeSet: CSSearchableItemAttributeSet { CSSearchableItemAttributeSet("Note") }
}

@main
enum IndexTests17 {
    static func main() async throws {
        let key = "book.part/一"
        let index = CSSearchableIndex()
        let book = Book(id: key)
        let hidden = Book(id: key, hideInSpotlight: true)
        try await index.encoreIndex([book, book], priority: 120)
        precondition(index.items.count == 1)
        precondition(index.items.first!.value.attributeSet.rankingHint == 100)
        precondition(book.fields.rankingHint == nil)
        try await index.encoreIndex([Note(id: key)], priority: 3)
        precondition(index.items.count == 2)
        try await index.encoreIndex([hidden, book], priority: 20)
        precondition(index.items.count == 1 && index.items.first!.value.attributeSet.title == "Note")
        try await index.encoreIndex([book, hidden], priority: 3)
        precondition(index.items.count == 1)
        try await index.encoreIndex([book, Book(id: "other")], priority: 3)
        try await index.encoreDelete(identifiedBy: [key, key], ofType: Book.self)
        precondition(index.items.count == 2)
        try await index.encoreDelete(ofType: Book.self)
        precondition(index.items.count == 1 && index.items.first!.value.attributeSet.title == "Note")
        index.rejectDeletion = true
        do {
            try await index.encoreIndex([hidden, Book(id: "new")], priority: 0)
            fatalError("lost the underlying index error")
        } catch IndexFailure.failed { precondition(index.items.count == 1) }
        CSSearchableIndex.available = false
        do {
            try await index.encoreIndex([book], priority: 3)
            fatalError("reported success with unavailable search")
        } catch let error as CocoaError { precondition(error.code == .featureUnsupported) }
        print("Spotlight identifiers, attribute copies, hidden items, selective deletion and errors passed")
    }
}
