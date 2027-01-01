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

#if ENCORE_TAG17
@_silgen_name("encoreWriteTag17")
@MainActor private func writeTag17<Content: View, Value: Hashable>(
    _ content: Content, _ value: Value, _ includeOptional: Bool
) -> AnyView

private final class EncoreTaskHolder {
    var task: Task<Void, Never>?
    func start(priority: TaskPriority, action: @escaping @Sendable () async -> Void) {
        task?.cancel()
        task = Task(priority: priority, operation: action)
    }
    func cancel() {
        task?.cancel()
        task = nil
    }
    deinit { task?.cancel() }
}

private struct EncoreTaskView<Content: View>: View {
    let content: Content
    let priority: TaskPriority
    let action: @Sendable () async -> Void
    private var holder = SwiftUI.State(initialValue: EncoreTaskHolder())

    var body: some View {
        content
            .onAppear { holder.wrappedValue.start(priority: priority, action: action) }
            .onDisappear { holder.wrappedValue.cancel() }
    }
}

private struct EncoreTaskValueView<Content: View, ID: Equatable>: View {
    let content: Content
    let id: ID
    let priority: TaskPriority
    let action: @Sendable () async -> Void
    private var holder = SwiftUI.State(initialValue: EncoreTaskHolder())

    var body: some View {
        content
            .onAppear { holder.wrappedValue.start(priority: priority, action: action) }
            .onChange(of: id) { _ in holder.wrappedValue.start(priority: priority, action: action) }
            .onDisappear { holder.wrappedValue.cancel() }
    }
}
#endif

/// `_TagTraitWritingModifier` is frozen in the SDK, so its layout is fixed.
@frozen public struct _TagTraitWritingModifier<TagValue: Hashable>: ViewModifier {
    public let tag: TagValue
    public let includeOptional: Bool
    @inlinable public init(tag: TagValue, includeOptional: Bool) {
        self.tag = tag
        self.includeOptional = includeOptional
    }
    @MainActor public func body(content: Content) -> some View {
#if ENCORE_TAG17
        writeTag17(content, tag, includeOptional)
#else
        content.tag(tag)
#endif
    }
}

// Both task modifiers are resilient: clients reach them only through the
// initializer below and the type's metadata. Their fields are those of the modifiers before them,
// in the same order: where an app takes one for the other (Availability.c), it still finds them.
@available(iOS 18.0, *)
public struct _TaskModifier2: ViewModifier {
    let action: @Sendable () async -> Void
    let priority: TaskPriority

    nonisolated public init(name: String, executorPreference taskExecutor: (any TaskExecutor)?, priority: TaskPriority,
                action: sending @escaping @isolated(any) () async -> Void) {
        self.priority = priority
        nonisolated(unsafe) let run = action
        self.action = { await run() }
    }
    public func body(content: Content) -> some View {
#if ENCORE_TAG17
        EncoreTaskView(content: content, priority: priority, action: action)
#else
        content.task(priority: priority, action)
#endif
    }
}

@available(iOS 18.0, *)
public struct _TaskValueModifier2<ID: Equatable>: ViewModifier {
    let action: @Sendable () async -> Void
    let priority: TaskPriority
    let id: ID

    nonisolated public init(id: ID, name: String, executorPreference taskExecutor: (any TaskExecutor)?, priority: TaskPriority,
                action: sending @escaping @isolated(any) () async -> Void) {
        self.id = id
        self.priority = priority
        nonisolated(unsafe) let run = action
        self.action = { await run() }
    }
    public func body(content: Content) -> some View {
#if ENCORE_TAG17
        EncoreTaskValueView(content: content, id: id, priority: priority, action: action)
#else
        content.task(id: id, priority: priority, action)
#endif
    }
}
#endif
