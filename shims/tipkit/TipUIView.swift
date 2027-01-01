import SwiftUI
import UIKit

/// What TipKit's UIKit views have in common: a TipView, and how it is to look.
@MainActor final class TipHost {
    let controller = UIHostingController(rootView: AnyView(EmptyView()))
    var framed = true, base = TipLook()
    var tip: (any Tip)?, action: (Tips.Action) -> Void = { _ in }, edge: Edge?
    var imageSize = CGSize.zero, imageStyle: (any ShapeStyle)?, viewStyle: (any TipViewStyle)?, cornerRadius: CGFloat = 13, background: UIColor?

    init() {
#if !ENCORE_IOS15
        controller.sizingOptions = .intrinsicContentSize
#endif
        controller.view.backgroundColor = .clear
    }
    func fill(_ view: UIView) {
        let inner = controller.view!
        inner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.leadingAnchor.constraint(equalTo: view.leadingAnchor), inner.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            inner.topAnchor.constraint(equalTo: view.topAnchor), inner.bottomAnchor.constraint(equalTo: view.bottomAnchor)])
    }
    func update() {
        guard let tip else { controller.rootView = AnyView(EmptyView()); return }
        var view = TipView(tip, arrowEdge: edge, action: action)
        view.framed = framed
        view.isChosen = !framed
        view.imageSize = imageSize == .zero ? nil : imageSize
        controller.rootView = AnyView(view.padding(framed ? 0 : 16).transformEnvironment(\.tipLook) { [self] look in
            look = base
            look.radius = cornerRadius
            if let imageStyle { look.imageStyle = AnyShapeStyle(imageStyle) }
            if let viewStyle { look.style = viewStyle }
            if let background { look.background = AnyShapeStyle(Color(uiColor: background)) }
        })
    }
}

/// The UIKit form of TipView. Apps add it once a tip's status is available and size it with constraints.
@MainActor @preconcurrency public final class TipUIView: UIView {
    private let host = TipHost()
    public var imageSize: CGSize { get { host.imageSize } set { host.imageSize = newValue; host.update() } }
    public var imageStyle: (any ShapeStyle)? { get { host.imageStyle } set { host.imageStyle = newValue; host.update() } }
    public var viewStyle: any TipViewStyle { get { host.viewStyle ?? MiniTipViewStyle() } set { host.viewStyle = newValue; host.update() } }
    public var cornerRadius: CGFloat { get { host.cornerRadius } set { host.cornerRadius = newValue; host.update() } }
    public override var backgroundColor: UIColor? { get { host.background } set { host.background = newValue; host.update() } }
    public init(_ tip: any Tip, arrowEdge: Edge? = nil, actionHandler: @escaping (Tips.Action) -> Void = { _ in }) {
        super.init(frame: .zero)
        (host.tip, host.edge, host.action) = (tip, arrowEdge, actionHandler)
        host.fill(self)
        host.update()
    }
    @_disfavoredOverload public init<Content: Tip>(_ tip: Content, arrowEdge: Edge? = nil, actionHandler: @escaping (Tips.Action) -> Void = { _ in }) {
        super.init(frame: .zero)
        (host.tip, host.edge, host.action) = (tip, arrowEdge, actionHandler)
        host.fill(self)
        host.update()
    }
    public required init?(coder: NSCoder) { nil }
}

@MainActor @preconcurrency public final class TipUICollectionViewCell: UICollectionViewCell {
    private let host = TipHost()
    public var imageSize: CGSize { get { host.imageSize } set { host.imageSize = newValue; host.update() } }
    public var imageStyle: (any ShapeStyle)? { get { host.imageStyle } set { host.imageStyle = newValue; host.update() } }
    public var viewStyle: any TipViewStyle { get { host.viewStyle ?? MiniTipViewStyle() } set { host.viewStyle = newValue; host.update() } }
    public var cornerRadius: CGFloat { get { host.cornerRadius } set { host.cornerRadius = newValue; host.update() } }
    public override var backgroundColor: UIColor? { get { host.background } set { host.background = newValue; host.update() } }
    @discardableResult public func configureTip(_ tip: any Tip, arrowEdge: Edge? = nil, actionHandler: @escaping (Tips.Action) -> Void = { _ in }) -> Self {
        (host.tip, host.edge, host.action) = (tip, arrowEdge, actionHandler)
        host.update()
        return self
    }
    @discardableResult @_disfavoredOverload public func configureTip<Content: Tip>(_ tip: Content, arrowEdge: Edge? = nil, actionHandler: @escaping (Tips.Action) -> Void = { _ in }) -> Self {
        configureTip(tip as any Tip, arrowEdge: arrowEdge, actionHandler: actionHandler)
    }
    public override init(frame: CGRect) { super.init(frame: frame); host.fill(contentView) }
    public required init?(coder: NSCoder) { super.init(coder: coder); host.fill(contentView) }
}

@MainActor @preconcurrency public final class TipUICollectionReusableView: UICollectionReusableView {
    private let host = TipHost()
    public var imageSize: CGSize { get { host.imageSize } set { host.imageSize = newValue; host.update() } }
    public var imageStyle: (any ShapeStyle)? { get { host.imageStyle } set { host.imageStyle = newValue; host.update() } }
    public var viewStyle: any TipViewStyle { get { host.viewStyle ?? MiniTipViewStyle() } set { host.viewStyle = newValue; host.update() } }
    public var cornerRadius: CGFloat { get { host.cornerRadius } set { host.cornerRadius = newValue; host.update() } }
    public override var backgroundColor: UIColor? { get { host.background } set { host.background = newValue; host.update() } }
    @discardableResult public func configureTip(_ tip: any Tip, arrowEdge: Edge? = nil, actionHandler: @escaping (Tips.Action) -> Void = { _ in }) -> Self {
        (host.tip, host.edge, host.action) = (tip, arrowEdge, actionHandler)
        host.update()
        return self
    }
    @discardableResult @_disfavoredOverload public func configureTip<Content: Tip>(_ tip: Content, arrowEdge: Edge? = nil, actionHandler: @escaping (Tips.Action) -> Void = { _ in }) -> Self {
        configureTip(tip as any Tip, arrowEdge: arrowEdge, actionHandler: actionHandler)
    }
    public override init(frame: CGRect) { super.init(frame: frame); host.fill(self) }
    public required init?(coder: NSCoder) { super.init(coder: coder); host.fill(self) }
}

/// A tip in a popover. It closes itself when the tip does.
@MainActor @preconcurrency public final class TipUIPopoverViewController: UIViewController, UIPopoverPresentationControllerDelegate {
    private let host = TipHost()
    private var token: NSObjectProtocol?
    public var backgroundColor: UIColor? { get { view.backgroundColor } set { view.backgroundColor = newValue; super.popoverPresentationController?.backgroundColor = newValue } }
    public var imageSize: CGSize { get { host.imageSize } set { host.imageSize = newValue; host.update() } }
    public var imageStyle: (any ShapeStyle)? { get { host.imageStyle } set { host.imageStyle = newValue; host.update() } }
    public var viewStyle: any TipViewStyle { get { host.viewStyle ?? MiniTipViewStyle() } set { host.viewStyle = newValue; host.update() } }
    public var presentationDelegate: (any UIPopoverPresentationControllerDelegate)? {
        get { super.popoverPresentationController?.delegate }
        set { super.popoverPresentationController?.delegate = newValue ?? self }
    }
    public var sourceItem: (any UIPopoverPresentationControllerSourceItem)? {
        get { super.popoverPresentationController?.sourceItem }
        set { super.popoverPresentationController?.sourceItem = newValue }
    }
    public override var popoverPresentationController: UIPopoverPresentationController? { super.popoverPresentationController }
    var closed: (() -> Void)?
    public func presentationControllerDidDismiss(_ controller: UIPresentationController) { closed?() }
    public convenience init(_ tip: any Tip, sourceItem: any UIPopoverPresentationControllerSourceItem, actionHandler: @escaping (Tips.Action) -> Void = { _ in }) {
        self.init(tip, look: TipLook(), sourceItem: sourceItem, actionHandler: actionHandler)
    }
    convenience init(_ tip: any Tip, look: TipLook, sourceItem: any UIPopoverPresentationControllerSourceItem, actionHandler: @escaping (Tips.Action) -> Void) {
        self.init(nibName: nil, bundle: nil)
        host.base = look
        (host.tip, host.action, host.framed) = (tip, actionHandler, false)
        modalPresentationStyle = .popover
        super.popoverPresentationController?.sourceItem = sourceItem
        super.popoverPresentationController?.delegate = self
        host.update()
    }
    @_disfavoredOverload public convenience init<Content: Tip>(_ tip: Content, sourceItem: any UIPopoverPresentationControllerSourceItem, actionHandler: @escaping (Tips.Action) -> Void = { _ in }) {
        self.init(tip as any Tip, sourceItem: sourceItem, actionHandler: actionHandler)
    }
    public override init(nibName: String?, bundle: Bundle?) { super.init(nibName: nibName, bundle: bundle) }
    public required init?(coder: NSCoder) { super.init(coder: coder) }
    public override func viewDidLoad() {
        super.viewDidLoad()
        addChild(host.controller)
        let inner = host.controller.view!
        inner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(inner)
        let area = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            inner.leadingAnchor.constraint(equalTo: area.leadingAnchor), inner.trailingAnchor.constraint(equalTo: area.trailingAnchor),
            inner.topAnchor.constraint(equalTo: area.topAnchor), inner.bottomAnchor.constraint(equalTo: area.bottomAnchor)])
        host.controller.didMove(toParent: self)
        token = NotificationCenter.default.addObserver(forName: Store.changed, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self, self.host.tip?.valid == false { self.presentingViewController?.dismiss(animated: true) } }
        }
    }
    deinit { token.map(NotificationCenter.default.removeObserver) }
    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        preferredContentSize = host.controller.sizeThatFits(in: CGSize(width: 320, height: 600))
    }
    public func adaptivePresentationStyle(for controller: UIPresentationController, traitCollection: UITraitCollection) -> UIModalPresentationStyle { .none }
}
