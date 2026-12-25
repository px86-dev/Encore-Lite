// Foundation seam: the SortDescriptor members iOS 17 added for key paths of types that are not NSObject (SwiftData
// models).
//
// iOS 16's SortDescriptor stores an order, a key string and a comparison, never a key path, and its layout cannot grow.
// A descriptor made here carries a registry key as its key string; `keyPath` looks the path up again. Descriptors that
// iOS 16 made itself (NSObject key paths) keep their Objective-C key string and report no Swift key path.
import Foundation

private final class _EncoreSortRegistry: @unchecked Sendable {
    static let shared = _EncoreSortRegistry()
    private let lock = NSLock()
    private var keys: [AnyKeyPath: String] = [:]
    private var paths: [String: AnyKeyPath] = [:]

    func key(for path: AnyKeyPath) -> String {
        lock.lock()
        defer { lock.unlock() }
        if let key = keys[path] { return key }
        let key = "encoreSortPath\(keys.count)"
        keys[path] = key
        paths[key] = path
        return key
    }

    func path(for key: String) -> AnyKeyPath? {
        lock.lock()
        defer { lock.unlock() }
        return paths[key]
    }
}

@available(macOS 14, iOS 17, tvOS 17, watchOS 10, *)
extension SortDescriptor {
    private static func _encoreMake(_ path: AnyKeyPath, _ order: SortOrder, _ selector: Selector) -> Self {
        let descriptor = NSSortDescriptor(key: _EncoreSortRegistry.shared.key(for: path),
                                          ascending: order == .forward, selector: selector)
        // The stored properties do not depend on Compared.
        return unsafeBitCast(SortDescriptor<NSObject>(descriptor, comparing: NSObject.self)!, to: Self.self)
    }

    private static func _encoreSelector(_ comparator: String.StandardComparator) -> Selector {
        var forward = comparator
        forward.order = .forward
        if forward == .localizedStandard { return #selector(NSString.localizedStandardCompare(_:)) }
        if forward == .localized { return #selector(NSString.localizedCompare(_:)) }
        return #selector(NSString.compare(_:))
    }

    public init<Value: Comparable>(_ keyPath: KeyPath<Compared, Value>, order: SortOrder = .forward) {
        self = Self._encoreMake(keyPath, order, #selector(NSNumber.compare(_:)))
    }

    public init<Value: Comparable>(_ keyPath: KeyPath<Compared, Value?>, order: SortOrder = .forward) {
        self = Self._encoreMake(keyPath, order, #selector(NSNumber.compare(_:)))
    }

    public init(_ keyPath: KeyPath<Compared, String>, comparator: String.StandardComparator = .localizedStandard) {
        self = Self._encoreMake(keyPath, comparator.order, Self._encoreSelector(comparator))
    }

    public init(_ keyPath: KeyPath<Compared, String?>, comparator: String.StandardComparator = .localizedStandard) {
        self = Self._encoreMake(keyPath, comparator.order, Self._encoreSelector(comparator))
    }

    // The order counts, whatever the comparator's own is.
    public init(_ keyPath: KeyPath<Compared, String>, comparator: String.StandardComparator = .localizedStandard, order: SortOrder) {
        self = Self._encoreMake(keyPath, order, Self._encoreSelector(comparator))
    }

    public init(_ keyPath: KeyPath<Compared, String?>, comparator: String.StandardComparator = .localizedStandard, order: SortOrder) {
        self = Self._encoreMake(keyPath, order, Self._encoreSelector(comparator))
    }

    public var keyPath: PartialKeyPath<Compared>? {
        for child in Mirror(reflecting: self).children where child.label == "keyString" {
            if let key = child.value as? String { return _EncoreSortRegistry.shared.path(for: key) as? PartialKeyPath<Compared> }
        }
        return nil
    }

    public var stringComparator: String.StandardComparator? {
        for child in Mirror(reflecting: self).children where child.label == "comparison" {
            for payload in Mirror(reflecting: child.value).children {
                if let comparator = payload.value as? String.StandardComparator { return comparator }
            }
        }
        return nil
    }
}
