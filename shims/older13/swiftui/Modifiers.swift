import Combine
import SwiftUI
import UIKit
import _Concurrency

// View modifiers added after iOS 13, built from facilities that exist on iOS 13.1.

extension View {
    public func onChange<V>(of value: V, perform action: @escaping (_ newValue: V) -> Void) -> some View where V : Equatable {
        modifier(EncoreUI13::_ValueActionModifier(value: value, action: action))
    }

    public func background<V>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View where V : View {
        background(content(), alignment: alignment)
    }

    // iOS 13 has no full-screen cover; the documented fallback is its sheet.
    public func fullScreenCover<Content>(isPresented: Binding<Bool>,
                                         onDismiss: (() -> Void)? = nil,
                                         @ViewBuilder content: @escaping () -> Content) -> some View where Content : View {
        sheet(isPresented: isPresented, onDismiss: onDismiss, content: content)
    }

    public func badge(_ count: Int) -> some View {
        modifier(EncoreBadgeModifier(text: count > 0 ? Text("\(count)") : nil))
    }

    public func badge(_ label: Text?) -> some View {
        modifier(EncoreBadgeModifier(text: label))
    }

    public func badge(_ key: LocalizedStringKey?) -> some View {
        modifier(EncoreBadgeModifier(text: key.map { Text($0) }))
    }

    @_disfavoredOverload
    public func badge<S>(_ label: S?) -> some View where S : StringProtocol {
        modifier(EncoreBadgeModifier(text: label.map { Text($0) }))
    }

    public func navigationBarTitleDisplayMode(_ displayMode: NavigationBarItem.TitleDisplayMode) -> some View {
        // iOS 13 can only change a title and its display mode together. Set the mode on the
        // existing navigation item instead so the current title is preserved.
        background(
            EncoreNavigationBarTitleDisplayMode(displayMode: displayMode)
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibility(hidden: true)
        )
    }
}

public struct _ValueActionModifier<Value: Equatable>: ViewModifier {
    public var value: Value
    public var action: (Value) -> Void

    @State private var previous: Value

    public init(value: Value, action: @escaping (Value) -> Void) {
        self.value = value
        self.action = action
        _previous = State(initialValue: value)
    }

    public func body(content: Content) -> some View {
        content.onReceive(Just(value)) { newValue in
            guard newValue != previous else { return }
            previous = newValue
            action(newValue)
        }
    }
}

public struct _TaskModifier: ViewModifier {
    public var priority: TaskPriority
    public var action: @Sendable () async -> Void

    @State private var task: Task<Void, Never>?
    @State private var isVisible: Bool

    public init(priority: TaskPriority, action: @escaping @Sendable () async -> Void) {
        self.priority = priority
        self.action = action
        _task = State(initialValue: nil)
        _isVisible = State(initialValue: false)
    }

    public func body(content: Content) -> some View {
        content
            .onAppear {
                isVisible = true
                startTask()
            }
            .onDisappear {
                isVisible = false
                cancelTask()
            }
    }

    private func startTask() {
        cancelTask()
        let action = self.action
        task = Task(priority: priority) { await action() }
    }

    private func cancelTask() {
        task?.cancel()
        task = nil
    }
}

public struct _TaskValueModifier<Value: Equatable>: ViewModifier {
    public var value: Value
    public var priority: TaskPriority
    public var action: @Sendable () async -> Void

    @State private var task: Task<Void, Never>?
    @State private var isVisible: Bool

    public init(value: Value, priority: TaskPriority, action: @escaping @Sendable () async -> Void) {
        self.value = value
        self.priority = priority
        self.action = action
        _task = State(initialValue: nil)
        _isVisible = State(initialValue: false)
    }

    public func body(content: Content) -> some View {
        content
            .onAppear {
                isVisible = true
                restartTaskIfVisible()
            }
            .onDisappear {
                isVisible = false
                cancelTask()
            }
            .modifier(EncoreUI13::_ValueActionModifier(value: value) { _ in
                restartTaskIfVisible()
            })
    }

    private func restartTaskIfVisible() {
        cancelTask()
        guard isVisible else { return }
        let action = self.action
        task = Task(priority: priority) { await action() }
    }

    private func cancelTask() {
        task?.cancel()
        task = nil
    }
}

private struct EncoreBadgeModifier: ViewModifier {
    let text: Text?

    func body(content: Content) -> some View {
        content.overlay(EncoreBadgeView(text: text), alignment: .topTrailing)
    }
}

private struct EncoreBadgeView: View {
    let text: Text?

    @ViewBuilder
    var body: some View {
        if let text = text {
            text
                .font(.caption)
                .lineLimit(1)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .foregroundColor(.white)
                .background(Color.red, alignment: .center)
                .clipShape(Capsule())
                .allowsHitTesting(false)
                .accessibility(hidden: true)
        }
    }
}

private struct EncoreNavigationBarTitleDisplayMode: UIViewRepresentable {
    let displayMode: NavigationBarItem.TitleDisplayMode

    func makeUIView(context: Context) -> EncoreNavigationBarTitleModeProbe {
        let probe = EncoreNavigationBarTitleModeProbe()
        probe.displayMode = displayMode
        return probe
    }

    func updateUIView(_ probe: EncoreNavigationBarTitleModeProbe, context: Context) {
        probe.displayMode = displayMode
        probe.apply()
    }
}

private final class EncoreNavigationBarTitleModeProbe: UIView {
    var displayMode: NavigationBarItem.TitleDisplayMode = .automatic

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isHidden = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        isUserInteractionEnabled = false
        isHidden = true
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { apply() }
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        if superview != nil { apply() }
    }

    func apply() {
        var page = enclosingViewController()
        while let current = page {
            if let navigation = current as? UINavigationController {
                apply(to: navigation.topViewController?.navigationItem ?? current.navigationItem)
                return
            }
            if let navigation = current.navigationController {
                apply(to: navigation.topViewController?.navigationItem ?? current.navigationItem)
                return
            }
            page = current.parent
        }
    }

    private func apply(to item: UINavigationItem) {
        switch displayMode {
        case .large: item.largeTitleDisplayMode = .always
        case .inline: item.largeTitleDisplayMode = .never
        case .automatic: item.largeTitleDisplayMode = .automatic
        @unknown default: item.largeTitleDisplayMode = .automatic
        }
    }

    private func enclosingViewController() -> UIViewController? {
        var responder: UIResponder? = next
        while let current = responder {
            if let controller = current as? UIViewController { return controller }
            responder = current.next
        }
        return nil
    }
}
