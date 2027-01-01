// What a list or a view shows, for Siri and Apple Intelligence (iOS 18.4, module _AppIntents_UIKit). iOS 16 never asks, so nothing has to answer. But a view
// controller of an app conforms to the protocols, and without them its conformance is one to nothing: Outlook crashed when a mail was opened (issue 323).
import AppIntents
import ObjectiveC
import UIKit

@MainActor public protocol UICollectionViewAppIntentsDataSource: AnyObject {
    @MainActor func collectionView(_ collectionView: UICollectionView, appEntityIdentifierForItemAt indexPath: IndexPath) -> EntityIdentifier?
}
extension UICollectionViewAppIntentsDataSource {
    @MainActor public func collectionView(_ collectionView: UICollectionView, appEntityIdentifierForItemAt indexPath: IndexPath) -> EntityIdentifier? { nil }
}
@MainActor public protocol UITableViewAppIntentsDataSource: AnyObject {
    @MainActor func tableView(_ tableView: UITableView, appEntityIdentifierForRowAt indexPath: IndexPath) -> EntityIdentifier?
}
extension UITableViewAppIntentsDataSource {
    @MainActor public func tableView(_ tableView: UITableView, appEntityIdentifierForRowAt indexPath: IndexPath) -> EntityIdentifier? { nil }
}

private final class WeakSource { weak var source: AnyObject?; init(_ source: AnyObject?) { self.source = source } }
@MainActor private var sourceKey: UInt8 = 0
@MainActor private var identifierKey: UInt8 = 0

extension UICollectionView {
    @MainActor @preconcurrency weak public var appIntentsDataSource: (any UICollectionViewAppIntentsDataSource)? {
        get { (objc_getAssociatedObject(self, &sourceKey) as? WeakSource)?.source as? any UICollectionViewAppIntentsDataSource }
        set { objc_setAssociatedObject(self, &sourceKey, WeakSource(newValue), .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}
extension UITableView {
    @MainActor @preconcurrency weak public var appIntentsDataSource: (any UITableViewAppIntentsDataSource)? {
        get { (objc_getAssociatedObject(self, &sourceKey) as? WeakSource)?.source as? any UITableViewAppIntentsDataSource }
        set { objc_setAssociatedObject(self, &sourceKey, WeakSource(newValue), .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}
extension UIView {
    @MainActor @preconcurrency public var appEntityIdentifier: EntityIdentifier? {
        get { objc_getAssociatedObject(self, &identifierKey) as? EntityIdentifier }
        set { objc_setAssociatedObject(self, &identifierKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}
