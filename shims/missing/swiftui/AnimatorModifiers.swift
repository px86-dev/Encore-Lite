// View.keyframeAnimator and View.phaseAnimator on the animators of Animators.swift, and the forms of View.animation and
// View.transaction that take a body.
//
// The app builds its content around a PlaceholderContentView<Self>. That type has no fields here: the transitions of the
// local baseline pass values of it around as such. What it shows is the content of a view modifier made for the placeholder's type,
// which SwiftUI finds by itself. In the environment it would be a new value with every update, and wake whatever reads the environment.
import SwiftUI

private struct EncorePlaced<Value>: ViewModifier {
    let shown: AnyView
    func body(content: Content) -> AnyView { shown }
}

@available(iOS 17.0, *)
public struct PlaceholderContentView<Value>: View {
    init() {}
    // A modifier's content has no fields either, and no initializer.
    public var body: some View { unsafeBitCast((), to: _ViewModifier_Content<EncorePlaced<Value>>.self) }
}

@available(iOS 17.0, *)
extension View {
    public func animation<V: View>(
        _ animation: Animation?, @ViewBuilder body: (EncoreSwiftUIMissing::PlaceholderContentView<Self>) -> V
    ) -> some View {
        encoreShown(in: body(.init()), transform: { if !$0.disablesAnimations { $0.animation = animation } })
    }

    public func transaction<V: View>(
        _ transform: @escaping (inout Transaction) -> Void, @ViewBuilder body: (EncoreSwiftUIMissing::PlaceholderContentView<Self>) -> V
    ) -> some View {
        encoreShown(in: body(.init()), transform: transform)
    }

    // The transaction of a modifier: its content goes on with the one from outside.
    private func encoreShown<V: View>(in view: V, transform: @escaping (inout Transaction) -> Void) -> some View {
        modifier(EncorePlaced<Self>(shown: AnyView(view)).transaction(transform))
    }

    private func encoreShown<V: View>(in view: V) -> some View { modifier(EncorePlaced<Self>(shown: AnyView(view))) }

    public func keyframeAnimator<Value>(
        initialValue: Value, trigger: some Equatable,
        @ViewBuilder content: @escaping @Sendable (EncoreSwiftUIMissing::PlaceholderContentView<Self>, Value) -> some View,
        @EncoreSwiftUIMissing::KeyframesBuilder<Value> keyframes: @escaping (Value) -> some EncoreSwiftUIMissing::Keyframes<Value>
    ) -> some View {
        encoreShown(in: EncoreSwiftUIMissing::KeyframeAnimator(initialValue: initialValue, trigger: trigger,
                                                               content: { content(.init(), $0) }, keyframes: keyframes))
    }

    public func keyframeAnimator<Value>(
        initialValue: Value, repeating: Bool = true,
        @ViewBuilder content: @escaping @Sendable (EncoreSwiftUIMissing::PlaceholderContentView<Self>, Value) -> some View,
        @EncoreSwiftUIMissing::KeyframesBuilder<Value> keyframes: @escaping (Value) -> some EncoreSwiftUIMissing::Keyframes<Value>
    ) -> some View {
        encoreShown(in: EncoreSwiftUIMissing::KeyframeAnimator(initialValue: initialValue, repeating: repeating,
                                                               content: { content(.init(), $0) }, keyframes: keyframes))
    }

    public func phaseAnimator<Phase: Equatable>(
        _ phases: some Sequence<Phase>,
        @ViewBuilder content: @escaping (EncoreSwiftUIMissing::PlaceholderContentView<Self>, Phase) -> some View,
        animation: @escaping (Phase) -> Animation? = { _ in .default }
    ) -> some View {
        encoreShown(in: EncoreSwiftUIMissing::PhaseAnimator(phases, content: { content(.init(), $0) }, animation: animation))
    }

    public func phaseAnimator<Phase: Equatable>(
        _ phases: some Sequence<Phase>, trigger: some Equatable,
        @ViewBuilder content: @escaping (EncoreSwiftUIMissing::PlaceholderContentView<Self>, Phase) -> some View,
        animation: @escaping (Phase) -> Animation? = { _ in .default }
    ) -> some View {
        encoreShown(in: EncoreSwiftUIMissing::PhaseAnimator(phases, trigger: trigger, content: { content(.init(), $0) },
                                                            animation: animation))
    }
}
