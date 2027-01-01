// TransactionKey (iOS 17) and PresentationSizing (iOS 18).
import SwiftUI

// iOS 16's Transaction has no public storage for custom keys. Reading one gives its default: an animation setting an app
// passes along this way has no effect, everything else about the transaction works.
@available(iOS 17.0, *)
public protocol TransactionKey {
    associatedtype Value
    static var defaultValue: Value { get }
    static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool
}
@available(iOS 17.0, *)
extension TransactionKey {
    public static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool { false }
}
@available(iOS 17.0, *)
extension TransactionKey where Value: Equatable {
    public static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool { lhs == rhs }
}
@available(iOS 17.0, *)
extension Transaction {
    @_silgen_name("$s7SwiftUI11TransactionVy5ValueQzxmcAA0C3KeyRzluig")
    public func encoreValue<K: EncoreSwiftUIMissing::TransactionKey>(_ key: K.Type) -> K.Value { K.defaultValue }
    @_silgen_name("$s7SwiftUI11TransactionVy5ValueQzxmcAA0C3KeyRzluis")
    public mutating func encoreSetValue<K: EncoreSwiftUIMissing::TransactionKey>(_ value: __owned K.Value, _ key: K.Type) {}
}

// iOS 16 decides the size of a sheet itself. The sizes are accepted and not used.
@available(iOS 17.0, *)
public struct PresentationSizingRoot {
    public func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize { proposal.replacingUnspecifiedDimensions() }
}
@available(iOS 17.0, *)
public struct PresentationSizingContext {}
@available(iOS 17.0, *)
public protocol PresentationSizing {
    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize
}
@available(iOS 17.0, *)
public struct AutomaticPresentationSizing: PresentationSizing, Sendable {
    public func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize { ProposedViewSize(width: nil, height: nil) }
}
@available(iOS 17.0, *)
public struct FormPresentationSizing: PresentationSizing, Sendable {
    public func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize { ProposedViewSize(width: nil, height: nil) }
}
@available(iOS 17.0, *)
public struct PagePresentationSizing: PresentationSizing, Sendable {
    public func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize { ProposedViewSize(width: nil, height: nil) }
}
@available(iOS 17.0, *)
public struct FittedPresentationSizing: PresentationSizing, Sendable {
    public func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize { ProposedViewSize(width: nil, height: nil) }
}
@available(iOS 17.0, *)
extension PresentationSizing where Self == FittedPresentationSizing { public static var fitted: Self { Self() } }
@available(iOS 17.0, *)
extension PresentationSizing where Self == AutomaticPresentationSizing { public static var automatic: Self { Self() } }
@available(iOS 17.0, *)
extension PresentationSizing where Self == FormPresentationSizing { public static var form: Self { Self() } }
@available(iOS 17.0, *)
extension PresentationSizing where Self == PagePresentationSizing { public static var page: Self { Self() } }
@available(iOS 17.0, *)
private protocol EncoreFittedSizingCheck {
    var encoreFitsVertically: Bool { get }
    var encoreStickyWidth: Bool { get }
    var encoreStickyHeight: Bool { get }
}
@available(iOS 17.0, *)
extension EncoreFittedSizingCheck {
    var encoreFitsVertically: Bool { false }
    var encoreStickyWidth: Bool { false }
    var encoreStickyHeight: Bool { false }
}
@available(iOS 17.0, *)
extension FittedPresentationSizing: EncoreFittedSizingCheck {
    var encoreFitsVertically: Bool { true }
}

@available(iOS 17.0, *)
private struct EncoreFittedPresentationSizing<Base: PresentationSizing>: PresentationSizing, EncoreFittedSizingCheck {
    let base: Base
    let horizontal: Bool
    let vertical: Bool
    var encoreFitsVertically: Bool { vertical }
    var encoreStickyWidth: Bool { (base as? EncoreFittedSizingCheck)?.encoreStickyWidth ?? false }
    var encoreStickyHeight: Bool { (base as? EncoreFittedSizingCheck)?.encoreStickyHeight ?? false }
    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        base.proposedSize(for: root, context: context)
    }
}

@available(iOS 17.0, *)
private struct EncoreStickySizing<Base: PresentationSizing>: PresentationSizing, EncoreFittedSizingCheck {
    let base: Base
    let encoreStickyWidth: Bool
    let encoreStickyHeight: Bool
    var encoreFitsVertically: Bool { (base as? EncoreFittedSizingCheck)?.encoreFitsVertically ?? false }
    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        base.proposedSize(for: root, context: context)
    }
}

private struct EncoreSheetSize17: PreferenceKey {
    static var defaultValue: CGSize { .zero }
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next.width.isFinite { value.width = max(value.width, next.width) }
        if next.height.isFinite { value.height = max(value.height, next.height) }
    }
}

// Use device pixels for stable detents. A zero-size pass can occur before
// layout or during dismissal and should not snap a visible sheet closed.
private func measuredDimension17(_ sample: CGFloat, previous: CGFloat, sticky: Bool, scale: CGFloat) -> CGFloat {
    guard sample.isFinite, sample > 0, scale.isFinite, scale > 0 else { return previous }
    let rounded = (sample * scale).rounded(.up) / scale
    guard rounded.isFinite else { return previous }
    return sticky ? max(previous, rounded) : rounded
}

@available(iOS 17.0, *)
private struct EncoreFittedSheetModifier: ViewModifier {
    let enabled: Bool
    let stickyWidth: Bool
    let stickyHeight: Bool
    @Environment(\.displayScale) private var scale
    private var measured = SwiftUI.State(initialValue: CGSize.zero)

    @ViewBuilder func body(content: Content) -> some View {
        if enabled || stickyWidth || stickyHeight {
            let current = measured.wrappedValue
            let sized = content
                .frame(minWidth: stickyWidth ? current.width : nil,
                       minHeight: stickyHeight ? current.height : nil)
                .background(GeometryReader { proxy in
                    Color.clear.preference(key: EncoreSheetSize17.self, value: proxy.size)
                })
                .onPreferenceChange(EncoreSheetSize17.self) { size in
                    let prev = measured.wrappedValue
                    let width = measuredDimension17(size.width, previous: prev.width, sticky: stickyWidth, scale: scale)
                    let height = measuredDimension17(size.height, previous: prev.height, sticky: stickyHeight, scale: scale)
                    let next = CGSize(width: width, height: height)
                    if next != prev { measured.wrappedValue = next }
                }
            #if !ENCORE_IOS15
            if enabled {
                sized.presentationDetents(current.height > 0 ? [.height(current.height)] : [.large])
            } else {
                sized
            }
            #else
            sized
            #endif
        } else {
            content
        }
    }
}

@available(iOS 17.0, *)
extension PresentationSizing {
    public func fitted(horizontal: Bool, vertical: Bool) -> some PresentationSizing {
        EncoreFittedPresentationSizing(base: self, horizontal: horizontal, vertical: vertical)
    }
    public func sticky(horizontal: Bool = false, vertical: Bool = false) -> some PresentationSizing {
        EncoreStickySizing(base: self, encoreStickyWidth: horizontal, encoreStickyHeight: vertical)
    }
}
@available(iOS 17.0, *)
extension View {
    public func presentationSizing<S: PresentationSizing>(_ sizing: S) -> some View {
        let options = sizing as? EncoreFittedSizingCheck
        return modifier(EncoreFittedSheetModifier(enabled: options?.encoreFitsVertically ?? false,
                                                  stickyWidth: options?.encoreStickyWidth ?? false,
                                                  stickyHeight: options?.encoreStickyHeight ?? false))
    }
}

@available(iOS 17.0, *)
public struct PaletteControlGroupStyle: ControlGroupStyle {
    public init() {}
    public func makeBody(configuration: ControlGroupStyleConfiguration) -> some View { HStack { configuration.content } }
}
