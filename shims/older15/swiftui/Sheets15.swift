// The height and look of sheets: iOS 16's settings on iOS 15's own sheet controller.
import SwiftUI
import UIKit

public protocol CustomPresentationDetent {
    static func height(in context: Context) -> CGFloat?
}
extension CustomPresentationDetent { public typealias Context = EncoreSwiftUI16::PresentationDetent.Context }

public struct PresentationDetent: Hashable, Sendable {
    enum Kind: Hashable, Sendable { case medium, large, fraction(CGFloat), height(CGFloat), custom(String) }
    let kind: Kind
    public static let medium = PresentationDetent(kind: .medium)
    public static let large = PresentationDetent(kind: .large)
    public static func fraction(_ fraction: CGFloat) -> PresentationDetent { PresentationDetent(kind: .fraction(fraction)) }
    public static func height(_ height: CGFloat) -> PresentationDetent { PresentationDetent(kind: .height(height)) }
    public static func custom<D: EncoreSwiftUI16::CustomPresentationDetent>(_ type: D.Type) -> PresentationDetent {
        let name = _mangledTypeName(type) ?? String(reflecting: type)
        encoreDetents.set(name) { D.height(in: $0) }
        return PresentationDetent(kind: .custom(name))
    }
    @dynamicMemberLookup public struct Context {
        public var maxDetentValue: CGFloat { limit }
        public subscript<T>(dynamicMember keyPath: KeyPath<EnvironmentValues, T>) -> T { values[keyPath: keyPath] }
        let limit: CGFloat
        let values: EnvironmentValues
    }

    fileprivate var name: String {
        switch kind {
        case .medium: return UISheetPresentationController.Detent.Identifier.medium.rawValue
        case .large: return UISheetPresentationController.Detent.Identifier.large.rawValue
        case .fraction(let f): return "encore.fraction.\(f)"
        case .height(let h): return "encore.height.\(h)"
        case .custom(let n): return "encore.custom." + n
        }
    }
    @MainActor fileprivate func make(_ limit: CGFloat, _ values: EnvironmentValues) -> UISheetPresentationController.Detent? {
        var height: CGFloat
        switch kind {
        case .medium: return .medium()
        case .large: return .large()
        case .fraction(let f): height = f >= 1 ? .infinity : limit * f
        case .height(let h): height = h
        case .custom(let n): guard let h = encoreDetents.get(n)?(Context(limit: limit, values: values)) else { return nil }; height = h
        }
        if height >= limit { height = limit }
        // iOS 15 has detents of any height; only the function for them is not public.
        let selector = NSSelectorFromString("_detentWithIdentifier:constant:")
        guard let method = class_getClassMethod(UISheetPresentationController.Detent.self, selector) else { return height > limit * 0.6 ? .large() : .medium() }
        typealias Make = @convention(c) (AnyClass, Selector, NSString, CGFloat) -> UISheetPresentationController.Detent?
        return unsafeBitCast(method_getImplementation(method), to: Make.self)(UISheetPresentationController.Detent.self, selector, name as NSString, height)
    }
}
private final class EncoreDetentTable: @unchecked Sendable {
    private var table: [String: (PresentationDetent.Context) -> CGFloat?] = [:]
    private let lock = NSLock()
    func set(_ name: String, _ height: @escaping (PresentationDetent.Context) -> CGFloat?) { lock.lock(); table[name] = height; lock.unlock() }
    func get(_ name: String) -> ((PresentationDetent.Context) -> CGFloat?)? { lock.lock(); defer { lock.unlock() }; return table[name] }
}
private let encoreDetents = EncoreDetentTable()

/// What the views in a sheet ask for, kept with its sheet controller.
@MainActor private final class EncoreSheetSettings: NSObject, UISheetPresentationControllerDelegate {
    var detents: Set<PresentationDetent>?
    var selection: Binding<PresentationDetent>?
    weak var previous: (any UIAdaptivePresentationControllerDelegate)?
    nonisolated(unsafe) static var key: UInt8 = 0

    static func of(_ sheet: UISheetPresentationController) -> EncoreSheetSettings {
        if let known = objc_getAssociatedObject(sheet, &key) as? EncoreSheetSettings { return known }
        let made = EncoreSheetSettings()
        objc_setAssociatedObject(sheet, &key, made, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return made
    }
    func apply(_ sheet: UISheetPresentationController, _ values: EnvironmentValues, animated: Bool) {
        guard let detents, !detents.isEmpty else { return }
        let window = sheet.presentedViewController.view.window ?? sheet.presentingViewController.view.window
        let whole = window?.bounds.height ?? UIScreen.main.bounds.height, limit = whole - (window?.safeAreaInsets.top ?? 20) - (window?.safeAreaInsets.bottom ?? 0) - 10
        let made = detents.compactMap { d in d.make(limit, values).map { (d, $0) } }.sorted { rank($0.0, limit) < rank($1.0, limit) }
        guard !made.isEmpty else { return }
        let change = { [self] in
            sheet.detents = made.map(\.1)
            if let selection { sheet.selectedDetentIdentifier = .init(selection.wrappedValue.name) }
        }
        animated ? sheet.animateChanges(change) : change()
        if selection != nil, sheet.delegate !== self { previous = sheet.delegate; sheet.delegate = self }
    }
    private func rank(_ detent: PresentationDetent, _ limit: CGFloat) -> CGFloat {
        switch detent.kind {
        case .medium: return limit / 2
        case .large: return .infinity
        case .fraction(let f): return limit * f
        case .height(let h): return h
        case .custom: return limit * 0.75
        }
    }
    func sheetPresentationControllerDidChangeSelectedDetentIdentifier(_ sheet: UISheetPresentationController) {
        guard let name = sheet.selectedDetentIdentifier?.rawValue, let detent = detents?.first(where: { $0.name == name }) else { return }
        selection?.wrappedValue = detent
    }
    // Everything else stays with SwiftUI's own delegate.
    override func responds(to selector: Selector!) -> Bool { super.responds(to: selector) || previous?.responds(to: selector) == true }
    override func forwardingTarget(for selector: Selector!) -> Any? { previous?.responds(to: selector) == true ? previous : super.forwardingTarget(for: selector) }
}

@_silgen_name("encoreSheetDidAttach")
private func sheetDidAttach(_ sheet: UIViewController)

final class EncoreSheetFinder: UIView {
    var apply: (@MainActor (UISheetPresentationController, Bool) -> Void)?
    private var shown = false
    override init(frame: CGRect) { super.init(frame: frame); isUserInteractionEnabled = false; isHidden = true }
    required init?(coder: NSCoder) { fatalError() }
    override func willMove(toWindow window: UIWindow?) { super.willMove(toWindow: window); if window != nil { find() } else { shown = false } }
    override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { find(); shown = true } }
    func find() {
        var responder: UIResponder? = next
        while let current = responder {
            if let controller = current as? UIViewController {
                var top = controller
                while let parent = top.parent { top = parent }
                if top.presentingViewController != nil, let sheet = top.presentationController as? UISheetPresentationController {
                    apply?(sheet, shown)
                    if !shown, window != nil { sheetDidAttach(top) }
                }
                return
            }
            responder = current.next
        }
    }
}
struct EncoreSheetSetting: UIViewRepresentable {
    let apply: @MainActor (UISheetPresentationController, EnvironmentValues, Bool) -> Void
    private func set(_ view: EncoreSheetFinder, _ context: Context) { let values = context.environment; view.apply = { apply($0, values, $1) } }
    func makeUIView(context: Context) -> EncoreSheetFinder { let view = EncoreSheetFinder(); set(view, context); return view }
    func updateUIView(_ view: EncoreSheetFinder, context: Context) { set(view, context); if view.window != nil { view.find() } }
}

extension View {
    nonisolated public func presentationDetents(_ detents: Set<EncoreSwiftUI16::PresentationDetent>) -> some View {
        background(EncoreSheetSetting { let s = EncoreSheetSettings.of($0); guard s.detents != detents else { return }; s.detents = detents; s.apply($0, $1, animated: $2) })
    }
    nonisolated public func presentationDetents(_ detents: Set<EncoreSwiftUI16::PresentationDetent>, selection: Binding<EncoreSwiftUI16::PresentationDetent>) -> some View {
        background(EncoreSheetSetting {
            let s = EncoreSheetSettings.of($0)
            s.selection = selection
            guard s.detents != detents || s.detents?.first(where: { [name = $0.selectedDetentIdentifier?.rawValue] in $0.name == name }) != selection.wrappedValue else { return }
            s.detents = detents
            s.apply($0, $1, animated: $2)
        })
    }
    nonisolated public func presentationDragIndicator(_ visibility: Visibility) -> some View {
        background(EncoreSheetSetting { sheet, _, _ in sheet.prefersGrabberVisible = visibility == .visible })
    }
    nonisolated public func presentationCornerRadius(_ cornerRadius: CGFloat?) -> some View {
        background(EncoreSheetSetting { sheet, _, _ in sheet.preferredCornerRadius = cornerRadius })
    }
    nonisolated public func presentationBackground<S: ShapeStyle>(_ style: S) -> some View { background(style, ignoresSafeAreaEdges: .all) }
    nonisolated public func presentationBackground<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View {
        background(alignment: alignment) { content().ignoresSafeArea() }
    }
    nonisolated public func toolbarRole(_ role: EncoreSwiftUI16::ToolbarRole) -> some View { self }
    nonisolated public func toolbarTitleMenu<C: View>(@ViewBuilder content: () -> C) -> some View { self }
}
public struct ToolbarRole: Sendable {
    let kind: UInt8
    public static var automatic: Self { Self(kind: 0) }
    public static var navigationStack: Self { Self(kind: 1) }
    public static var browser: Self { Self(kind: 2) }
    public static var editor: Self { Self(kind: 3) }
}
