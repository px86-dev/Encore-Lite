import UIKit
import ObjectiveC

private var iconKey: UInt8 = 0
private var footerKey: UInt8 = 0

@MainActor private final class GlyphFit {
    weak var image: UIView?
    var applied = CGAffineTransform.identity

    func restore() {
        if let image, image.transform == applied { image.transform = .identity }
        image = nil
    }

    static func canMove(_ image: UIView, to target: CGRect, in host: UIView) -> Bool {
        guard let parent = image.superview, image.transform.isIdentity, !image.bounds.isEmpty,
              (image as? UIImageView)?.isAnimating != true, (image as? UIImageView)?.isHighlighted != true, !image.isHidden, image.alpha > 0 else { return false }
        var node: UIView? = image
        while let view = node, view !== host {
            if view.isHidden || view.alpha == 0 || !view.transform.isIdentity ||
                view.layer.mask != nil || view.layer.animationKeys()?.isEmpty == false { return false }
            if view !== image && view.clipsToBounds && !view.bounds.contains(view.convert(target, from: host)) {
                return false
            }
            node = view.superview
        }
        return node === host && !parent.convert(target, from: host).isEmpty
    }

    func fit(_ image: UIView, to target: CGRect, in host: UIView) {
        guard let parent = image.superview, image.transform.isIdentity,
              !image.bounds.isEmpty, image.layer.animation(forKey: "transform") == nil else { return }
        let r = parent.convert(target, from: host)
        let scale = min(1, r.width / image.bounds.width, r.height / image.bounds.height)
        guard scale.isFinite, scale > 0 else { return }
        applied = CGAffineTransform(translationX: r.midX - image.center.x, y: r.midY - image.center.y)
            .scaledBy(x: scale, y: scale)
        self.image = image
        image.transform = applied
    }
}

// Search only the visual contents of a glass item. Never walk through another
// control or an independently scrolling subtree in order to modify its icons.
@MainActor private final class GlassIconLayout {
    let cloudFit = GlyphFit()
    let textFit = GlyphFit()
    var busy = false

    func restore() {
        cloudFit.restore()
        textFit.restore()
    }

    func layout(_ button: UIView) {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        restore()
        guard button.window != nil, !button.isHidden, !button.bounds.isEmpty else { return }
        let control = button as? UIButton
        let primary = control?.imageView
        var stack = [button]
        var images: [UIImageView] = []
        var marks: [UILabel] = []
        var outlines: [CAShapeLayer] = []
        while let view = stack.popLast() {
            if view !== button && (view.isHidden || view.alpha == 0 || view is UIControl || view is UIScrollView ||
                view is UIVisualEffectView || view === primary) { continue }
            if let image = view as? UIImageView, let glyph = image.image, image.transform.isIdentity,
               !glyph.isEqual(control?.currentBackgroundImage),
               !glyph.isEqual(primary?.image),
               EncoreGlassGeometry.foreground(image.convert(image.bounds, to: button), in: button.bounds) {
                images.append(image)
            }
            if let mark = view as? UILabel, mark.numberOfLines == 1, mark.text?.isEmpty == false,
               EncoreGlassGeometry.foreground(mark.convert(mark.bounds, to: button), in: button.bounds) {
                marks.append(mark)
            }
            for case let shape as CAShapeLayer in view.layer.sublayers ?? [] {
                guard !shape.isHidden, shape.opacity > 0, shape.strokeEnd > shape.strokeStart,
                      (shape.strokeColor?.alpha ?? 0) > 0, shape.path != nil else { continue }
                outlines.append(shape)
            }
            stack.append(contentsOf: view.subviews)
        }
        // A custom glyph and a button image can be independently centered
        // by UIKit. Split their shared slot only when both are really drawn.
        // Avoid guessing which layer is foreground in composite artwork.
        let glyph: UIView
        if images.count == 1, let image = images.first {
            glyph = image
        } else if images.isEmpty, marks.count == 1, let mark = marks.first, primary != nil {
            // Text-backed marks have no UIImage. Do not rearrange ordinary
            // titles unless the two visible elements actually collide.
            glyph = mark
        } else { return }
        let glyphRect = glyph.convert(glyph.bounds, to: button)
        if let image = primary, let symbol = image.image, !image.isHidden, image.alpha > 0,
           image.isDescendant(of: button), image.transform.isIdentity,
           !symbol.isEqual((glyph as? UIImageView)?.image),
           EncoreGlassGeometry.foreground(image.convert(image.bounds, to: button), in: button.bounds),
           let pair = EncoreGlassGeometry.pair(in: button.bounds,
               cloud: image.convert(image.bounds, to: button), glyph: glyphRect,
               rtl: button.effectiveUserInterfaceLayoutDirection == .rightToLeft) {
            guard GlyphFit.canMove(image, to: pair.0, in: button),
                  GlyphFit.canMove(glyph, to: pair.1, in: button) else { return }
            cloudFit.fit(image, to: pair.0, in: button)
            textFit.fit(glyph, to: pair.1, in: button)
            return
        }
        // Progress outlines and glyphs share a local parent. Preserve paths,
        // their animation and the control's frame. Only fit the inner mark.
        guard glyph is UIImageView else { return }
        for shape in outlines where shape.superlayer === glyph.superview?.layer {
            guard let path = shape.path else { continue }
            let frame = button.layer.convert(path.boundingBoxOfPath, from: shape)
            if EncoreGlassGeometry.foreground(frame, in: button.bounds),
               let target = EncoreGlassGeometry.inner(glyphRect, in: frame),
               GlyphFit.canMove(glyph, to: target, in: button) {
                textFit.fit(glyph, to: target, in: button)
                return
            }
        }
    }
}

@_silgen_name("encoreManagesFooter17")
private func managesFooter(_ scroll: UIScrollView) -> Bool
@MainActor @_cdecl("encoreRefreshFooter17")
public func encoreRefreshFooter17(_ scroll: UIScrollView) {
    (objc_getAssociatedObject(scroll, &footerKey) as? GlassFooter)?.refresh()
}

// Exclude the controls themselves, not the fade extending above them.
@MainActor @_cdecl("encoreFooterInset17")
public func encoreFooterInset17(_ scroll: UIScrollView) -> CGFloat {
    guard let footer = objc_getAssociatedObject(scroll, &footerKey) as? GlassFooter,
          footer.superview === scroll, !footer.isHidden else { return 0 }
    return footer.coveredBottom
}

@MainActor private final class GlassFooter: UIView {
    let anchors = NSHashTable<UIView>.weakObjects()
    weak var depth: NSLayoutConstraint?
    private(set) var coveredBottom: CGFloat = 0
    func refresh() {
        coveredBottom = 0
        guard let scroll = superview as? UIScrollView, !managesFooter(scroll), let window = scroll.window else {
            isHidden = true
            return
        }
        let viewport = scroll.convert(scroll.bounds, to: window)
        let safe = window.safeAreaLayoutGuide.layoutFrame.intersection(viewport)
        var height: CGFloat = 0
        for item in anchors.allObjects where item.window === window {
            guard let r = floatingRect(item, in: window), r.intersects(viewport),
                  safe.maxY - r.maxY <= r.height, r.minY > safe.midY else { continue }
            coveredBottom = max(coveredBottom, viewport.maxY - r.minY)
            height = max(height, min(viewport.height, viewport.maxY - r.minY + r.height))
        }
        isHidden = height == 0
        if let depth, abs(depth.constant - height) > 1 / window.screen.scale { depth.constant = height }
    }
    let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    let fade = CAGradientLayer()
    let shade = CAGradientLayer()
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        layer.zPosition = 900
        addSubview(blur)
        layer.addSublayer(shade)
        layer.mask = fade
        fade.colors = [UIColor.clear.cgColor, UIColor.black.cgColor, UIColor.black.cgColor]
        fade.locations = [0, 0.44, 1]
    }
    required init?(coder: NSCoder) { nil }
    override func layoutSubviews() {
        super.layoutSubviews()
        refresh()
        let dark = traitCollection.userInterfaceStyle == .dark
        let color: UIColor = dark ? .black : .white
        blur.frame = bounds
        blur.isHidden = UIAccessibility.isReduceTransparencyEnabled
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shade.frame = bounds
        fade.frame = bounds
        let alpha: CGFloat = blur.isHidden ? 1 : (dark ? 0.79 : 0.73)
        shade.colors = [color.withAlphaComponent(alpha * 0.4).cgColor,
                        color.withAlphaComponent(alpha).cgColor, color.cgColor]
        shade.locations = [0, 0.48, 1]
        CATransaction.commit()
    }
}

@MainActor private func floatingRect(_ item: UIView, in window: UIWindow) -> CGRect? {
    var node: UIView? = item
    while let view = node, view !== window {
        if view.isHidden || view.alpha == 0 || view is UIScrollView ||
            view is UITabBar || view is UIToolbar || view is UINavigationBar { return nil }
        node = view.superview
    }
    return node === window ? item.convert(item.bounds, to: window) : nil
}

@MainActor private func backingScroll(_ item: UIView) -> UIScrollView? {
    guard let window = item.window, let rect = floatingRect(item, in: window) else { return nil }
    let safe = window.safeAreaLayoutGuide.layoutFrame
    guard rect.minY > safe.midY, safe.maxY - rect.maxY <= rect.height else { return nil }
    var child = item
    while let root = child.superview, root !== window {
        var stack = Array(root.subviews.prefix { $0 !== child })
        while let candidate = stack.popLast() {
            if candidate.isHidden || candidate.alpha == 0 || candidate is GlassFooter { continue }
            let frame = candidate.convert(candidate.bounds, to: window)
            if !frame.intersects(rect) && candidate.clipsToBounds { continue }
            if let scroll = candidate as? UIScrollView, frame.intersects(rect),
               frame.contains(CGPoint(x: rect.midX, y: rect.midY)),
               scroll is UITextView || scroll.contentSize.height > scroll.bounds.height { return scroll }
            stack.append(contentsOf: candidate.subviews)
        }
        child = root
    }
    return nil
}

@MainActor private final class GlassAnchor {
    weak var footer: GlassFooter?
    weak var item: UIView?
    func detach() {
        if let item { footer?.anchors.remove(item) }
        footer?.refresh()
        footer = nil
        item = nil
    }
}

private var anchorKey: UInt8 = 0
@MainActor private func registerFooter(_ item: UIView, host: UIView) {
    let state = objc_getAssociatedObject(host, &anchorKey) as? GlassAnchor ?? GlassAnchor()
    let scroll = backingScroll(item)
    if state.item !== item || state.footer?.superview !== scroll { state.detach() }
    guard let scroll else { return }
    let footer: GlassFooter
    if let cached = objc_getAssociatedObject(scroll, &footerKey) as? GlassFooter {
        footer = cached
    } else {
        footer = GlassFooter(frame: .zero)
        footer.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(footer)
        let guide = scroll.frameLayoutGuide
        let depth = footer.heightAnchor.constraint(equalToConstant: 0)
        footer.depth = depth
        NSLayoutConstraint.activate([footer.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
            footer.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: guide.trailingAnchor), depth])
        objc_setAssociatedObject(scroll, &footerKey, footer, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }
    state.item = item
    state.footer = footer
    objc_setAssociatedObject(host, &anchorKey, state, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    footer.anchors.add(item)
    footer.refresh()
}

@MainActor private final class AccessoryLayouts {
    var active = [GlassIconLayout]()
    func reset() {
        active.forEach { $0.restore() }
        active.removeAll(keepingCapacity: true)
    }
    func fit(_ view: UIView) {
        let layout = GlassIconLayout()
        layout.layout(view)
        if layout.textFit.image != nil || layout.cloudFit.image != nil { active.append(layout) }
    }
}

@MainActor @_cdecl("encoreGlassAccessories17")
public func encoreGlassAccessories17(_ host: UIVisualEffectView, _ enabled: Bool) {
    let layouts = objc_getAssociatedObject(host, &iconKey) as? AccessoryLayouts ?? AccessoryLayouts()
    UIView.performWithoutAnimation { layouts.reset() }
    if !enabled || host.window == nil {
        (objc_getAssociatedObject(host, &anchorKey) as? GlassAnchor)?.detach()
        objc_setAssociatedObject(host, &iconKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return
    }
    var node: UIView? = host.superview
    var owner: UIButton?
    while let current = node, !(current is UIScrollView), !(current is UIWindow) {
        if let button = current as? UIButton { owner = button; break }
        node = current.superview
    }
    objc_setAssociatedObject(host, &iconKey, layouts, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    var hasAction = owner != nil
    UIView.performWithoutAnimation {
        if let owner {
            layouts.fit(owner)
            return
        }
        var stack = [host.contentView]
        while let view = stack.popLast() {
            if view is UIVisualEffectView || view is UIScrollView || view.isHidden || view.alpha == 0 { continue }
            if let button = view as? UIButton {
                hasAction = true
                layouts.fit(button)
            } else if view.subviews.contains(where: { $0 is UIImageView }),
                      view.layer.sublayers?.contains(where: { $0 is CAShapeLayer }) == true {
                layouts.fit(view)
            } else {
                stack.append(contentsOf: view.subviews)
            }
        }
    }
    if hasAction || host.gestureRecognizers?.isEmpty == false {
        registerFooter((owner as UIView?) ?? host, host: host)
    } else {
        (objc_getAssociatedObject(host, &anchorKey) as? GlassAnchor)?.detach()
    }
}
