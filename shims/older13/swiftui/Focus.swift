// Focus state and focused values added after iOS 13, built on UIKit responders and SwiftUI's environment.
import SwiftUI
import UIKit

// MARK: - FocusState

private final class EncoreFocusStateBox<Value> {
    var value: Value
    init(_ value: Value) { self.value = value }
}

@frozen
@propertyWrapper
public struct FocusState<Value: Hashable>: DynamicProperty {
    // Matches SwiftUI's frozen field order: value, location (optional class), resetValue.
    @usableFromInline internal var value: Value
    @usableFromInline internal var location: AnyObject?
    @usableFromInline internal var resetValue: Value

    public init() where Value == Bool {
        self.value = false
        self.location = EncoreFocusStateBox<Value>(false)
        self.resetValue = false
    }

    public init<T>() where Value == T?, T: Hashable {
        self.value = nil
        self.location = EncoreFocusStateBox<Value>(nil)
        self.resetValue = nil
    }

    public var wrappedValue: Value {
        get { (location as? EncoreFocusStateBox<Value>)?.value ?? value }
        nonmutating set {
            (location as? EncoreFocusStateBox<Value>)?.value = newValue
        }
    }

    public var projectedValue: Binding {
        let box = location as? EncoreFocusStateBox<Value>
        return Binding(_binding: SwiftUI.Binding(
            get: { box?.value ?? value },
            set: { newValue in
                box?.value = newValue
            }
        ))
    }

    @frozen
    @propertyWrapper
    public struct Binding {
        private var _binding: SwiftUI.Binding<Value>

        fileprivate init(_binding: SwiftUI.Binding<Value>) {
            self._binding = _binding
        }

        public var wrappedValue: Value {
            get { _binding.wrappedValue }
            nonmutating set { _binding.wrappedValue = newValue }
        }

        public var projectedValue: FocusState<Value>.Binding {
            self
        }
    }
}

// MARK: - Focused values

public protocol FocusedValueKey {
    associatedtype Value
}

public struct FocusedValues {
    private var storage: [ObjectIdentifier: Any] = [:]

    init() {}

    public subscript<Key>(key: Key.Type) -> Key.Value? where Key: FocusedValueKey {
        get {
            storage[ObjectIdentifier(Key.self)] as? Key.Value
        }
        set {
            let identifier = ObjectIdentifier(Key.self)
            if let newValue = newValue {
                storage[identifier] = newValue
            } else {
                storage.removeValue(forKey: identifier)
            }
        }
    }
}

private struct EncoreFocusedValuesKey: EnvironmentKey {
    static var defaultValue: FocusedValues { FocusedValues() }
}

extension EnvironmentValues {
    fileprivate var encoreFocusedValues: FocusedValues {
        get { self[EncoreFocusedValuesKey.self] }
        set { self[EncoreFocusedValuesKey.self] = newValue }
    }
}

@propertyWrapper
public struct FocusedValue<Value>: DynamicProperty {
    private let keyPath: KeyPath<FocusedValues, Value?>
    private var environment = Environment(\.encoreFocusedValues)

    public init(_ keyPath: KeyPath<FocusedValues, Value?>) {
        self.keyPath = keyPath
    }

    public var wrappedValue: Value? {
        environment.wrappedValue[keyPath: keyPath]
    }
}

private struct EncoreFocusedValueModifier<Value>: ViewModifier {
    let keyPath: WritableKeyPath<FocusedValues, Value?>
    let value: Value?
    private var environment = Environment(\.encoreFocusedValues)

    func body(content: Content) -> some View {
        var values = environment.wrappedValue
        values[keyPath: keyPath] = value
        return content.environment(\.encoreFocusedValues, values)
    }
}

extension View {
    nonisolated public func focusedValue<Value>(
        _ keyPath: WritableKeyPath<FocusedValues, Value?>,
        _ value: Value
    ) -> some View {
        modifier(EncoreFocusedValueModifier(keyPath: keyPath, value: value))
    }

    nonisolated public func focusedValue<Value>(
        _ keyPath: WritableKeyPath<FocusedValues, Value?>,
        _ value: Value?
    ) -> some View {
        modifier(EncoreFocusedValueModifier(keyPath: keyPath, value: value))
    }
}

// MARK: - UIKit focus bridge

private struct EncoreFocusActions {
    let isFocused: () -> Bool
    let focus: () -> Void
    let blurIfFocused: () -> Void
}

private struct EncoreFocusBridge: UIViewRepresentable {
    let actions: EncoreFocusActions

    func makeCoordinator() -> EncoreFocusCoordinator {
        EncoreFocusCoordinator(actions: actions)
    }

    func makeUIView(context: Context) -> EncoreFocusProbeView {
        let view = EncoreFocusProbeView()
        view.coordinator = context.coordinator
        context.coordinator.attach(view)
        return view
    }

    func updateUIView(_ view: EncoreFocusProbeView, context: Context) {
        context.coordinator.update(actions: actions, probe: view)
    }

    static func dismantleUIView(_ view: EncoreFocusProbeView, coordinator: EncoreFocusCoordinator) {
        coordinator.tearDown()
        view.coordinator = nil
    }
}

private final class EncoreFocusCoordinator {
    private var actions: EncoreFocusActions
    private var desired: Bool
    private var pendingFocus: Bool
    private weak var probe: EncoreFocusProbeView?
    private weak var target: UIView?
    private var observers: [NSObjectProtocol] = []

    init(actions: EncoreFocusActions) {
        self.actions = actions
        let focused = actions.isFocused()
        desired = focused
        pendingFocus = focused
        installObservers()
    }

    deinit {
        removeObservers()
    }

    func attach(_ probe: EncoreFocusProbeView) {
        self.probe = probe
    }

    func update(actions: EncoreFocusActions, probe: EncoreFocusProbeView) {
        self.actions = actions
        self.probe = probe
        // Reused cells can be showing a different text input since the last update.
        refreshTarget()
        let focused = actions.isFocused()
        if focused != desired {
            desired = focused
            pendingFocus = focused
            if !focused, let target = target, target.isFirstResponder {
                _ = target.resignFirstResponder()
            }
        } else if !focused {
            pendingFocus = false
        }
        reconcile()
    }

    func hierarchyChanged() {
        refreshTarget()
        reconcile()
    }

    func tearDown() {
        removeObservers()
        probe = nil
        target = nil
    }

    private func refreshTarget() {
        guard let probe = probe else { return }
        target = probe.locateUniqueTextInput()
    }

    private func reconcile() {
        if desired {
            guard pendingFocus, let target = target, target.window != nil else { return }
            if target.isFirstResponder {
                pendingFocus = false
                return
            }
            if target.becomeFirstResponder() {
                pendingFocus = false
            }
        }
        // Only an explicit true-to-false update should resign an input.
        // Layout can run before UIKit sends its begin-editing notification.
    }

    private func inputDidBeginEditing() {
        if !actions.isFocused() {
            actions.focus()
        }
        desired = true
        pendingFocus = false
    }

    private func inputDidEndEditing() {
        if actions.isFocused() {
            actions.blurIfFocused()
        }
        desired = actions.isFocused()
        pendingFocus = false
    }

    private func installObservers() {
        let center = NotificationCenter.default
        for name in [UITextField.textDidBeginEditingNotification,
                     UITextView.textDidBeginEditingNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
                guard let self = self,
                      let input = note.object as? UIView,
                      input === self.target else { return }
                self.inputDidBeginEditing()
            })
        }
        for name in [UITextField.textDidEndEditingNotification,
                     UITextView.textDidEndEditingNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
                guard let self = self,
                      let input = note.object as? UIView,
                      input === self.target else { return }
                self.inputDidEndEditing()
            })
        }
    }

    private func removeObservers() {
        let center = NotificationCenter.default
        observers.forEach { center.removeObserver($0) }
        observers.removeAll()
    }
}

private final class EncoreFocusProbeView: UIView {
    weak var coordinator: EncoreFocusCoordinator?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        backgroundColor = .clear
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        coordinator?.hierarchyChanged()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        coordinator?.hierarchyChanged()
        if window != nil {
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.window != nil else { return }
                self.coordinator?.hierarchyChanged()
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        coordinator?.hierarchyChanged()
    }

    func locateUniqueTextInput() -> UIView? {
        guard let window = window, bounds.width > 0, bounds.height > 0 else { return nil }
        var matches: [UIView] = []
        collectTextInputs(in: window, into: &matches)
        return matches.count == 1 ? matches[0] : nil
    }

    private func collectTextInputs(in view: UIView, into matches: inout [UIView]) {
        if let field = view as? UITextField, matchesBounds(of: field) {
            matches.append(field)
        } else if let textView = view as? UITextView, matchesBounds(of: textView) {
            matches.append(textView)
        }
        for subview in view.subviews {
            collectTextInputs(in: subview, into: &matches)
        }
    }

    private func matchesBounds(of input: UIView) -> Bool {
        guard let window = window, input.window === window,
              input.bounds.width > 0, input.bounds.height > 0,
              isVisible(input) else { return false }
        let mine = convert(bounds, to: window)
        let theirs = input.convert(input.bounds, to: window)
        let tolerance: CGFloat = 1
        return abs(mine.minX - theirs.minX) <= tolerance
            && abs(mine.minY - theirs.minY) <= tolerance
            && abs(mine.width - theirs.width) <= tolerance
            && abs(mine.height - theirs.height) <= tolerance
    }

    private func isVisible(_ view: UIView) -> Bool {
        guard let window = window else { return false }
        var current: UIView? = view
        while let candidate = current {
            if candidate.isHidden || candidate.alpha <= 0.01 { return false }
            if candidate === window { return true }
            current = candidate.superview
        }
        return false
    }
}

// MARK: - Focus modifiers

extension View {
    nonisolated public func focused(_ condition: FocusState<Bool>.Binding) -> some View {
        let actions = EncoreFocusActions(
            isFocused: { condition.wrappedValue },
            focus: {
                if !condition.wrappedValue { condition.wrappedValue = true }
            },
            blurIfFocused: {
                if condition.wrappedValue { condition.wrappedValue = false }
            }
        )
        return background(
            EncoreFocusBridge(actions: actions)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
                .accessibility(hidden: true)
        )
    }

    nonisolated public func focused<Value: Hashable>(
        _ binding: FocusState<Value>.Binding,
        equals value: Value
    ) -> some View {
        let actions = EncoreFocusActions(
            isFocused: { binding.wrappedValue == value },
            focus: {
                if binding.wrappedValue != value { binding.wrappedValue = value }
            },
            blurIfFocused: {
                guard binding.wrappedValue == value else { return }
                if let flag = value as? Bool, let opposite = (!flag) as? Value {
                    binding.wrappedValue = opposite
                } else if let none = Optional<Any>.none as? Value {
                    binding.wrappedValue = none
                }
            }
        )
        return background(
            EncoreFocusBridge(actions: actions)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
                .accessibility(hidden: true)
        )
    }
}
