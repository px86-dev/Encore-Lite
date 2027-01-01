// Typed forwarding for ToolbarContent wrappers whose concrete content type is only known at runtime (iOS 15).
// SwiftUI hands over the attribute holding the wrapper; the boxed content's native _makeContent builds the toolbar items.
import SwiftUI

public class EncoreToolbarContentBase {
    nonisolated func make(_ content: _GraphValue<EncoreToolbarItemsContent>,
                          _ inputs: _GraphInputs,
                          _ resolved: inout _ToolbarItemList) { fatalError() }
}

final class EncoreToolbarBox<Base: ToolbarContent>: EncoreToolbarContentBase {
    let base: Base
    init(_ base: Base) { self.base = base }

    override func make(_ content: _GraphValue<EncoreToolbarItemsContent>,
                       _ inputs: _GraphInputs,
                       _ resolved: inout _ToolbarItemList) {
        Base._makeContent(content: content[\.[EncoreToolbarKey(last: EncoreToolbarLast(base))]], inputs: inputs, resolved: &resolved)
    }
}

// The items are made once, for the type the content has then. What stands behind an `if` can be of another type later, and iOS 15 does not make
// new items for that: those that are there keep the last value of their own type (Claude, issue 258).
private final class EncoreToolbarLast<Base: ToolbarContent>: Hashable {
    var base: Base
    init(_ base: Base) { self.base = base }
    static func == (a: EncoreToolbarLast, b: EncoreToolbarLast) -> Bool { a === b }
    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}
private struct EncoreToolbarKey<Base: ToolbarContent>: Hashable { let last: EncoreToolbarLast<Base> }

@frozen public struct EncoreToolbarItemsContent: CustomizableToolbarContent {
    @usableFromInline nonisolated(unsafe) var storage: AnyObject

    init<Base: ToolbarContent>(_ base: Base) {
        storage = EncoreToolbarBox(base)
    }

    init(storage: AnyObject) {
        self.storage = storage
    }

    fileprivate subscript<Base: ToolbarContent>(content: EncoreToolbarKey<Base>) -> Base {
        if let box = storage as? EncoreToolbarBox<Base> { content.last.base = box.base }
        return content.last.base
    }

    // The type is only in the value. SwiftUI hands over the attribute that holds it.
    nonisolated public static func _makeContent(content: _GraphValue<EncoreToolbarItemsContent>,
                                                inputs: _GraphInputs,
                                                resolved: inout _ToolbarItemList) {
        if let value = graphValue(content), !(value.storage is EncoreToolbarBox<ToolbarItemGroup<EmptyView>>) {
            (value.storage as! EncoreToolbarContentBase).make(content, inputs, &resolved)
        } else {
            // A native item group can take a key path now and read it after AnyView
            // finishes building its child. Keep the views (including their actions) live.
            ToolbarItemGroup<AnyView>._makeContent(content: content[\.deferredGroup], inputs: inputs, resolved: &resolved)
        }
    }

    nonisolated private var deferredGroup: ToolbarItemGroup<AnyView> {
        var items: [(ToolbarItemPlacement, AnyView)] = []
        collectToolbarItems(storage, into: &items, depth: 0)
        var views = items.first?.1 ?? AnyView(EmptyView())
        for (_, next) in items.dropFirst() {
            let previous = views
            views = AnyView(HStack {
                previous
                next
            })
        }
        return ToolbarItemGroup(placement: items.first?.0 ?? .automatic) { views }
    }

    public typealias Body = Never
    public var body: Never { return fatalError() }
}

// ../runtime/SettledValue.c
@_silgen_name("encore_settled_value") private func encoreGetGraphValue(_ attribute: UInt32, _ type: Any.Type) -> UnsafeRawPointer?

private func graphValue<Value>(_ value: _GraphValue<Value>) -> Value? {
    precondition(MemoryLayout<_GraphValue<Value>>.size == 4)
    let pointer = encoreGetGraphValue(unsafeBitCast(value, to: UInt32.self), Value.self)
    return pointer?.assumingMemoryBound(to: Value.self).pointee
}

private func collectToolbarItems(_ content: Any, into items: inout [(ToolbarItemPlacement, AnyView)], depth: Int) {
    guard depth < 16 else { return }
    let mirror = Mirror(reflecting: content)
    let children = mirror.children
    if mirror.displayStyle == .tuple || mirror.displayStyle == .optional || content is EncoreToolbarContentBase {
        for child in children { collectToolbarItems(child.value, into: &items, depth: depth + 1) }
        return
    }
    // State, models and actions inside an item aren't toolbar containers.
    // Following their references can revisit an entire conversation graph.
    guard content is any ToolbarContent || mirror.displayStyle == .enum else { return }
    let typeName = String(describing: type(of: content)).prefix(while: { $0 != "<" })
    if typeName == "ToolbarItem" || typeName == "ToolbarItemGroup" {
        let placement = children.lazy.compactMap { $0.value as? ToolbarItemPlacement }.first ?? .automatic
        if let view = children.lazy.compactMap({ $0.value as? any View }).first {
            items.append((placement, AnyView(view)))
            return
        }
    }
    // Content of the app's own is asked for its body, as long as nothing in it (state, environment, bindings) needs SwiftUI to install it first.
    let isOurs = typeName == "TupleToolbarContent" || typeName.hasPrefix("SharedBackgroundVisibility")
        || typeName.hasPrefix("Encore") || typeName == "_ConditionalContent" || typeName == "Storage" || typeName == "ModifiedContent"
    if !isOurs, let item = content as? any ToolbarContent {
        if !children.contains(where: { $0.value is any DynamicProperty }), let body = expandedBody(item) {
            collectToolbarItems(body, into: &items, depth: depth + 1)
        }
        return
    }
    guard isOurs else { return }
    for child in children { collectToolbarItems(child.value, into: &items, depth: depth + 1) }
}

private func expandedBody<Item: ToolbarContent>(_ item: Item) -> Any? {
    guard Item.Body.self != Never.self, Item.Body.self != Item.self, Thread.isMainThread else { return nil }
    return MainActor.assumeIsolated { item.body as Any }
}
