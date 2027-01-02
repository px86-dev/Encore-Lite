// View modifiers, gestures, statics and protocol default implementations newer than iOS 16.
import SwiftUI
import UIKit

// MARK: - Popovers and search

// popoverCore: Popover.c and Popover.s beside this file.
extension View {
    @available(iOS 17.0, *)
    public func searchPresentationToolbarBehavior(_ behavior: SearchPresentationToolbarBehavior) -> some View { self }
}

@available(iOS 17.0, *)
public struct SearchPresentationToolbarBehavior {
    let avoidsHiding: Bool
    public static var avoidHidingContent: SearchPresentationToolbarBehavior { Self(avoidsHiding: true) }
    public static var automatic: SearchPresentationToolbarBehavior { Self(avoidsHiding: false) }
}

// MARK: - Toolbar

// ToolbarContentBuilder wraps content behind `if #available` in this. A generic ToolbarContent cannot be erased
// on iOS 16, so the items' placements and views are read out of it and rebuilt.
#if ENCORE_IOS15
// Apple's is frozen with a single class reference, and clients copy it on that assumption.
@available(iOS 17.0, *)
@frozen public struct LimitedAvailabilityToolbarContent: ToolbarContent, CustomizableToolbarContent {
    @usableFromInline let storage: AnyObject

    public init<Content: ToolbarContent>(erasing content: Content) {
        storage = EncoreToolbarBox(content)
    }

    @ToolbarContentBuilder public var body: some CustomizableToolbarContent {
        EncoreToolbarItemsContent(storage: storage)
    }
}
#else
@available(iOS 17.0, *)
final class EncoreToolbarItems {
    struct Item {
        let id: String
        let placement: ToolbarItemPlacement
        let view: AnyView
    }
    let items: [Item]
    init(_ items: [Item]) { self.items = items }
}

// Apple's is frozen with a single class reference, and clients copy it on that assumption.
@available(iOS 17.0, *)
@frozen public struct LimitedAvailabilityToolbarContent: ToolbarContent, CustomizableToolbarContent {
    @usableFromInline let storage: AnyObject

    public init<Content: ToolbarContent>(erasing content: Content) {
        var found: [EncoreToolbarItems.Item] = []
        Self.collect(content, into: &found, depth: 0)
        storage = EncoreToolbarItems(found)
    }

    private static func collect(_ value: Any, into items: inout [EncoreToolbarItems.Item], depth: Int) {
        guard depth < 8 else { return }
        let children = Array(Mirror(reflecting: value).children)
        if String(describing: type(of: value)).hasPrefix("ToolbarItem") {
            let placement = children.lazy.compactMap { $0.value as? ToolbarItemPlacement }.first ?? .automatic
            if let view = children.lazy.compactMap({ $0.value as? any View }).first {
                items.append(EncoreToolbarItems.Item(id: children.lazy.compactMap { $0.value as? String }.first ?? "encore.\(items.count)", placement: placement, view: AnyView(view)))
                return
            }
        }
        for child in children { collect(child.value, into: &items, depth: depth + 1) }
    }

    @ToolbarContentBuilder public var body: some CustomizableToolbarContent {
        let items = (storage as! EncoreToolbarItems).items
        ToolbarItem(id: items.first?.id ?? "encore", placement: items.first?.placement ?? .automatic) {
            HStack(spacing: 0) {
                ForEach(items.indices, id: \.self) { index in items[index].view }
            }
        }
    }
}
#endif

// MARK: - Magnify gesture

@available(iOS 17.0, *)
public struct MagnifyGesture: Gesture {
    public struct Value: Equatable {
        public var time: Date
        public var magnification: CGFloat
        public var velocity: CGFloat
        public var startAnchor: UnitPoint
        public var startLocation: CGPoint
    }

    public var minimumScaleDelta: CGFloat
    public init(minimumScaleDelta: CGFloat = 0.01) { self.minimumScaleDelta = minimumScaleDelta }

    // iOS 16's gesture reports only the scale: the anchor is the centre.
    public var body: _MapGesture<MagnificationGesture, Value> {
        MagnificationGesture(minimumScaleDelta: minimumScaleDelta).map {
            Value(time: Date(), magnification: $0, velocity: 0, startAnchor: .center, startLocation: .zero)
        }
    }
}

// MARK: - Statics

extension AccessibilityTraits {
    // iOS 16 has no tab bar trait.
    @available(iOS 17.0, *)
    public static var isTabBar: AccessibilityTraits { [] }
}

extension RedactionReasons {
    @available(iOS 17.0, *)
    public static var invalidated: RedactionReasons { RedactionReasons(rawValue: 4) }
}

// MARK: - Default implementations of requirements iOS 16's protocols do not have

// Apps' conformances point at these, but iOS 16 never calls them: the requirement itself is absent.
extension UIViewRepresentable {
    @available(iOS 17.0, *)
    public static func _layoutOptions(_ provider: UIViewType) -> _PlatformViewRepresentableLayoutOptions { [] }
}

extension UIViewControllerRepresentable {
    @available(iOS 17.0, *)
    public static func _layoutOptions(_ provider: UIViewControllerType) -> _PlatformViewRepresentableLayoutOptions { [] }
}

#if !ENCORE_IOS15
private struct EncoreEmptyRoot<Root> {}

extension Layout {
    var encoreNothing: EmptyView { EmptyView() }

    @available(iOS 17.0, *)
    public static func _makeLayoutView(root: _GraphValue<Self>, inputs: _ViewInputs,
                                       body: (_Graph, _ViewInputs) -> _ViewListOutputs) -> _ViewOutputs {
        EmptyView._makeView(view: root[\.encoreNothing], inputs: inputs)
    }
}
#endif

extension Shape {
    var encoreUnused: Void { () }
}

// MARK: - iOS 26 list and container layout modifiers

private struct EncoreRowInsetOverrides: Sendable {
    var top: CGFloat?
    var leading: CGFloat?
    var bottom: CGFloat?
    var trailing: CGFloat?

    mutating func apply(_ edges: Edge.Set, _ length: CGFloat?) {
        if edges.contains(.top) { top = length }
        if edges.contains(.leading) { leading = length }
        if edges.contains(.bottom) { bottom = length }
        if edges.contains(.trailing) { trailing = length }
    }

    var resolved: EdgeInsets? {
        guard top != nil || leading != nil || bottom != nil || trailing != nil else { return nil }
        // Approximate SwiftUI's default iOS list row insets for edges the caller did not specify.
        return EdgeInsets(top: top ?? 11, leading: leading ?? 20, bottom: bottom ?? 11, trailing: trailing ?? 20)
    }
}

private protocol EncorePartialListRowInsets {
    nonisolated var encoreRowInsetOverrides: EncoreRowInsetOverrides { get }
}

private struct EncoreListRowInsetsView<Content: View>: View, EncorePartialListRowInsets {
    nonisolated(unsafe) let content: Content
    nonisolated let encoreRowInsetOverrides: EncoreRowInsetOverrides

    nonisolated init(content: Content, edges: Edge.Set, length: CGFloat?) {
        self.content = content
        var overrides = (content as? any EncorePartialListRowInsets)?.encoreRowInsetOverrides ?? EncoreRowInsetOverrides()
        overrides.apply(edges, length)
        self.encoreRowInsetOverrides = overrides
    }

    var body: some View {
        content.listRowInsets(encoreRowInsetOverrides.resolved)
    }
}

extension ModifiedContent: EncorePartialListRowInsets where Content: EncorePartialListRowInsets {
    nonisolated var encoreRowInsetOverrides: EncoreRowInsetOverrides { content.encoreRowInsetOverrides }
}

extension View {
    // Merge chained edge-specific listRowInsets calls and keep default insets on unspecified edges.
    nonisolated public func listRowInsets(_ edges: Edge.Set = .all, _ length: CGFloat?) -> some View {
        EncoreListRowInsetsView(content: self, edges: edges, length: length)
    }
    nonisolated public func listSectionMargins(_ edges: Edge.Set = .all, _ length: CGFloat?) -> some View { self }
    nonisolated public func containerCornerOffset(_ edges: Edge.Set, sizeToFit: Bool = false) -> some View { self }
}
