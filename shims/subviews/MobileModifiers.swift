#if ENCORE_MOBILE
import SwiftUI

// Apps built with a recent SDK compile both sides of availability checks into
// `View.task` and `View.tag`: the new modifier on the newest OS and the older
// one everywhere else. The running OS always takes the older branch, but the
// app still needs the new modifier *types* to build the metadata of the
// result (`_ConditionalContent<ModifiedContent<…, New>, ModifiedContent<…, Old>>`).
// A missing type yields NULL metadata and SwiftUI traps while instantiating it.
//
// These stand-ins keep the names, generic shape, layout and initializers the
// apps use and apply the equivalent iOS 16 modifier when asked to render.

/// `_TagTraitWritingModifier` is frozen in the SDK, so its layout is fixed.
@frozen public struct _TagTraitWritingModifier<TagValue: Hashable>: ViewModifier {
    public let tag: TagValue
    public let includeOptional: Bool
    @inlinable public init(tag: TagValue, includeOptional: Bool) {
        self.tag = tag
        self.includeOptional = includeOptional
    }
    public func body(content: Content) -> some View { content.tag(tag) }
}

// Both task modifiers are resilient: clients reach them only through the
// initializer below and the type's metadata.
// The field order must match the older _TaskModifier / _TaskValueModifier:
// an app whose minimum is at least 26.4 inlines task(name:) with the check for
// 26.4 folded to true, so it calls the initializer below, while the opaque
// result type the app was compiled with still resolves at run time to the old
// modifier on iOS 16. The old value witnesses then copy and retain this value
// as though action came first (swift_retain on the function pointer crashed
// Ariane). Keeping the same layout makes both descriptions of the bytes true.
@available(iOS 18.0, *)
public struct _TaskModifier2: ViewModifier {
    let action: @Sendable () async -> Void
    let priority: TaskPriority

    nonisolated public init(name: String, executorPreference taskExecutor: (any TaskExecutor)?, priority: TaskPriority,
                action: sending @escaping @isolated(any) () async -> Void) {
        nonisolated(unsafe) let run = action
        self.action = { await run() }
        self.priority = priority
    }
    public func body(content: Content) -> some View { content.task(priority: priority, action) }
}

@available(iOS 18.0, *)
public struct _TaskValueModifier2<ID: Equatable>: ViewModifier {
    let action: @Sendable () async -> Void
    let priority: TaskPriority
    let id: ID

    nonisolated public init(id: ID, name: String, executorPreference taskExecutor: (any TaskExecutor)?, priority: TaskPriority,
                action: sending @escaping @isolated(any) () async -> Void) {
        nonisolated(unsafe) let run = action
        self.action = { await run() }
        self.priority = priority
        self.id = id
    }
    public func body(content: Content) -> some View { content.task(id: id, priority: priority, action) }
}
#endif
