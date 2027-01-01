import Foundation
#if !ENCORE_INDEX_TEST
import AppIntents
import CoreSpotlight
#endif

#if ENCORE_IOS17 || ENCORE_IOS26
// iOS 17 contains an earlier SPI version with only attributeSet. Its
// descriptor cannot dispatch the hideInSpotlight witness added in 18.4.
// Keep the public protocol and both requirement descriptors together.
// The resilient default lets a client built with 18.0 omit the new witness.
public protocol IndexedEntity: AppEntity {
    var attributeSet: CSSearchableItemAttributeSet { get }
    var hideInSpotlight: Bool { get }
}
extension IndexedEntity {
    public var hideInSpotlight: Bool { false }
}

private enum SpotlightKeys17 {
    // Encode the full type and its own stable identifier separately. A
    // delimiter cannot appear in a base64 token. Deletes consequently affect
    // only items previously created for this entity type by this adapter.
    static func domain<T>(_ type: T.Type) -> String {
        "encore.entity.1." + Data(String(reflecting: type).utf8).base64EncodedString()
    }
    static func key(_ domain: String, _ identifier: String) -> String {
        domain + "." + Data(identifier.utf8).base64EncodedString()
    }
}

extension CSSearchableIndex {
    @_silgen_name("$sSo17CSSearchableIndexC10AppIntentsE05indexC8Entities_8priorityySayxG_SitYaKAC13IndexedEntityRzlF")
    public func encoreIndex<T: IndexedEntity>(_ entities: [T], priority: Int) async throws {
        if entities.isEmpty { return }
        guard CSSearchableIndex.isIndexingAvailable() else { throw CocoaError(.featureUnsupported) }
        let domain = SpotlightKeys17.domain(T.self)
        // A hidden entry wins over all other versions in the same batch.
        // Never fetch its attributes, and remove any earlier public copy.
        var hidden = Set<String>()
        var order: [String] = []
        var updates: [String: T] = [:]
        for entity in entities {
            let key = SpotlightKeys17.key(domain, entity.id.entityIdentifierString)
            if entity.hideInSpotlight {
                hidden.insert(key)
                updates.removeValue(forKey: key)
            } else if !hidden.contains(key) {
                if updates.updateValue(entity, forKey: key) == nil { order.append(key) }
            }
        }
        if !hidden.isEmpty {
            try await deleteSearchableItems(withIdentifiers: hidden.sorted())
        }
        try Task.checkCancellation()
        var items: [CSSearchableItem] = []
        for key in order {
            guard let entity = updates[key] else { continue }
            guard let fields = entity.attributeSet.copy() as? CSSearchableItemAttributeSet else {
                throw CocoaError(.coderInvalidValue)
            }
            if priority != 0 || fields.rankingHint == nil {
                fields.rankingHint = NSNumber(value: min(100, max(0, priority)))
            }
            items.append(CSSearchableItem(uniqueIdentifier: key, domainIdentifier: domain, attributeSet: fields))
        }
        if !items.isEmpty {
            try Task.checkCancellation()
            try await indexSearchableItems(items)
        }
    }

    @_silgen_name("$sSo17CSSearchableIndexC10AppIntentsE06deleteC8Entities12identifiedBy6ofTypeySay2IDQzG_xmtYaKAC13IndexedEntityRzlF")
    public func encoreDelete<T: IndexedEntity>(identifiedBy ids: [T.ID], ofType type: T.Type) async throws {
        if ids.isEmpty { return }
        guard CSSearchableIndex.isIndexingAvailable() else { throw CocoaError(.featureUnsupported) }
        let domain = SpotlightKeys17.domain(type)
        let keys = ids.map { SpotlightKeys17.key(domain, $0.entityIdentifierString) }
        try await deleteSearchableItems(withIdentifiers: Array(Set(keys)).sorted())
    }

    @_silgen_name("$sSo17CSSearchableIndexC10AppIntentsE06deleteC8Entities6ofTypeyxm_tYaKAC13IndexedEntityRzlF")
    public func encoreDelete<T: IndexedEntity>(ofType type: T.Type) async throws {
        guard CSSearchableIndex.isIndexingAvailable() else { throw CocoaError(.featureUnsupported) }
        try await deleteSearchableItems(withDomainIdentifiers: [SpotlightKeys17.domain(type)])
    }
}
#else
// iOS 16 cannot store indexed AppEntity instances. Signal the unavailable
// feature to the caller rather than claiming that device search was updated.
extension CSSearchableIndex {
    @_silgen_name("$sSo17CSSearchableIndexC10AppIntentsE05indexC8Entities_8priorityySayxG_SitYaKAC13IndexedEntityRzlF")
    public func encoreIndex<T: IndexedEntity>(_ entities: [T], priority: Int) async throws {
        throw CocoaError(.featureUnsupported)
    }

    @_silgen_name("$sSo17CSSearchableIndexC10AppIntentsE06deleteC8Entities6ofTypeyxm_tYaKAC13IndexedEntityRzlF")
    public func encoreDelete<T: IndexedEntity>(ofType type: T.Type) async throws {
        throw CocoaError(.featureUnsupported)
    }
}
#endif

#if !ENCORE_INDEX_TEST
extension CSSearchableItemAttributeSet {
    // Nothing on this system looks for the entity behind an item.
    @_silgen_name("$sSo28CSSearchableItemAttributeSetC10AppIntentsE09associateE6Entity_8priorityyx_SitAC07IndexedH0RzlF")
    public func encoreAssociate<T: IndexedEntity>(_ entity: T, priority: Int) {}
}
#endif
