// Values and small functions newer than iOS 16 that have a direct equivalent there.
import SwiftUI
import UIKit

extension KeyEquivalent {
    @_silgen_name("$s7SwiftUI13KeyEquivalentV2eeoiySbAC_ACtFZ")
    public static func encoreEqual(_ lhs: KeyEquivalent, _ rhs: KeyEquivalent) -> Bool { lhs.character == rhs.character }
}

#if !ENCORE_IOS15
extension ContentTransition {
    @_silgen_name("$s7SwiftUI17ContentTransitionV11numericText5valueACSd_tFZ")
    public static func encoreNumericText(value: Double) -> ContentTransition { .numericText(countsDown: false) }
}
#endif

extension AccessibilityTraits {
    public static var isToggle: AccessibilityTraits {
        @_silgen_name("$s7SwiftUI19AccessibilityTraitsV8isToggleACvgZ") get { .isButton }
    }
}

extension UIViewRepresentableContext {
    @MainActor @_silgen_name("$s7SwiftUI26UIViewRepresentableContextV7animate7changes10completionyyyXE_yycSgtF")
    public func encoreAnimate(changes: () -> Void, completion: (() -> Void)?) {
#if ENCORE_IOS17
        if let animation = transaction.animation, !transaction.disablesAnimations {
            UIView.animate(animation, changes: changes, completion: completion)
        } else {
            changes()
            completion?()
        }
#else
        changes()
        completion?()
#endif
    }
}

// Keep the client's selection representation, including disjoint ranges.
@available(iOS 18.0, *)
public struct TextSelection: Equatable, Hashable {
    public enum Indices: Equatable, Hashable {
        case selection(Range<String.Index>)
        case multiSelection(RangeSet<String.Index>)
    }
    public var indices: Indices
    public init(range: Range<String.Index>) { indices = .selection(range) }
    public init(insertionPoint: String.Index) { indices = .selection(insertionPoint..<insertionPoint) }
    public init(ranges: RangeSet<String.Index>) { indices = .multiSelection(ranges) }
    public var isInsertion: Bool { if case .selection(let range) = indices { range.isEmpty } else { false } }
}

// TextField/TextEditor have fixed SwiftUI types. Report the insertion
// point following a text edit without looking up unrelated first responders.
// Cursor-only movement still requires native selection support.
@available(iOS 18.0, *)
func encoreEditedText17(_ text: Binding<String>, _ selection: Binding<EncoreSwiftUIMissing::TextSelection?>) -> Binding<String> {
    Binding(get: { text.wrappedValue }, set: { proposed, transaction in
        let previous = text.wrappedValue
        let before = selection.wrappedValue
        text.transaction(transaction).wrappedValue = proposed
        let accepted = text.wrappedValue
        guard selection.wrappedValue == before else { return }
        // Prefer a known replacement range to disambiguate repeated letters.
        var known: Range<String.Index>?
        if let before, case .selection(let range) = before.indices { known = range }
        guard let end = encoreAcceptedInsertion17(previous, accepted, known) else { return }
        selection.transaction(transaction).wrappedValue = .init(insertionPoint: end)
    })
}

@available(iOS 18.0, *)
extension TextField {
    public init(text: Binding<String>, selection: Binding<TextSelection?>, prompt: Text?, axis: Axis?, @ViewBuilder label: () -> Label) {
        let edited = encoreEditedText17(text, selection)
#if ENCORE_IOS15
        self.init(text: edited, prompt: prompt, label: label)
#else
        if let axis { self.init(text: edited, prompt: prompt, axis: axis, label: label) } else { self.init(text: edited, prompt: prompt, label: label) }
#endif
    }
}
@available(iOS 18.0, *)
extension TextField where Label == Text {
    public init(_ titleKey: LocalizedStringKey, text: Binding<String>, selection: Binding<TextSelection?>, prompt: Text? = nil, axis: Axis? = nil) {
        self.init(text: text, selection: selection, prompt: prompt, axis: axis) { Text(titleKey) }
    }
    public init<S: StringProtocol>(_ title: S, text: Binding<String>, selection: Binding<TextSelection?>, prompt: Text?, axis: Axis?) {
        self.init(text: text, selection: selection, prompt: prompt, axis: axis) { Text(title) }
    }
}

@available(iOS 17.0, *)
extension Color.EncoreSwiftUIMissing::Resolved: @retroactive Animatable {
    public typealias AnimatableData = AnimatablePair<Float, AnimatablePair<Float, AnimatablePair<Float, Float>>>
    public var animatableData: AnimatableData {
        get { .init(linearRed, .init(linearGreen, .init(linearBlue, opacity))) }
        set { (linearRed, linearGreen, linearBlue, opacity) = (newValue.first, newValue.second.first, newValue.second.second.first, newValue.second.second.second) }
    }
}

@available(iOS 17.0, *)
extension Color {
    @_silgen_name("$s7SwiftUI5ColorVyA2C8ResolvedVcfC")
    public init(encoreResolved c: Color.EncoreSwiftUIMissing::Resolved) {
        self.init(.sRGB, red: Double(c.red), green: Double(c.green), blue: Double(c.blue), opacity: Double(c.opacity))
    }
}

extension UIViewControllerRepresentableContext {
    @MainActor @_silgen_name("$s7SwiftUI36UIViewControllerRepresentableContextV7animate7changes10completionyyyXE_yycSgtF")
    public func encoreAnimate(changes: () -> Void, completion: (() -> Void)?) {
#if ENCORE_IOS17
        if let animation = transaction.animation, !transaction.disablesAnimations {
            UIView.animate(animation, changes: changes, completion: completion)
        } else {
            changes()
            completion?()
        }
#else
        changes()
        completion?()
#endif
    }
}

// How far the corners of the window reach into a view (iOS 26). There are no window controls to stay clear of.
@frozen public struct RectangleCornerInsets: Hashable, Sendable {
    public var topLeading: CGSize, topTrailing: CGSize, bottomLeading: CGSize, bottomTrailing: CGSize
    public init() { self.init(topLeading: .zero, topTrailing: .zero, bottomLeading: .zero, bottomTrailing: .zero) }
    public init(topLeading: CGSize, topTrailing: CGSize, bottomLeading: CGSize, bottomTrailing: CGSize) {
        (self.topLeading, self.topTrailing, self.bottomLeading, self.bottomTrailing) = (topLeading, topTrailing, bottomLeading, bottomTrailing)
    }
    public static func == (a: Self, b: Self) -> Bool {
        a.topLeading == b.topLeading && a.topTrailing == b.topTrailing && a.bottomLeading == b.bottomLeading && a.bottomTrailing == b.bottomTrailing
    }
    public func hash(into hasher: inout Hasher) {
        for size in [topLeading, topTrailing, bottomLeading, bottomTrailing] { hasher.combine(size.width); hasher.combine(size.height) }
    }
}
extension GeometryProxy {
    public var containerCornerInsets: EncoreSwiftUIMissing::RectangleCornerInsets {
        @_silgen_name("$s7SwiftUI13GeometryProxyVAAE21containerCornerInsetsAA09RectanglefG0Vvg") get { EncoreSwiftUIMissing::RectangleCornerInsets() }
    }
}

extension Color {
    // Color.exposureAdjust(_:) (iOS 26), which is compiled into apps, asks for this: the linear parts times a factor.
    @_silgen_name("$s7SwiftUI5ColorVAAE12_linearScaleyACSfF")
    public func encoreLinearScale(_ factor: Float) -> Color {
        let color = UIColor(self)
        return Color(uiColor: UIColor { traits in
            guard let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB),
                  let c = color.resolvedColor(with: traits).cgColor.converted(to: space, intent: .defaultIntent, options: nil)?.components, c.count == 4,
                  let scaled = CGColor(colorSpace: space, components: [c[0] * CGFloat(factor), c[1] * CGFloat(factor), c[2] * CGFloat(factor), c[3]]) else { return color }
            return UIColor(cgColor: scaled)
        })
    }
}
