// Graceful iOS 26 UIKit corner configuration fallbacks for iOS 17.0 (module-abi-name: UIKit).
// Maps UICornerRadius / UICornerConfiguration onto CALayer cornerRadius & maskedCorners.
import ObjectiveC
import UIKit

public struct UICornerRadius: Hashable, Sendable, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral {
    fileprivate var value: Double
    fileprivate var isConcentric: Bool

    private init(_ value: Double, concentric: Bool = false) {
        self.value = value.isFinite ? max(0, value) : 0
        self.isConcentric = concentric
    }

    public static func fixed(_ radius: Double) -> UICornerRadius {
        UICornerRadius(radius)
    }

    public init(integerLiteral value: Int) { self.init(Double(value)) }
    public init(floatLiteral value: Double) { self.init(value) }

    public static func containerConcentric(minimum: CGFloat? = nil) -> Self {
        Self(Double(minimum ?? 0), concentric: true)
    }
}

public struct UICornerConfiguration: Hashable, Sendable {
    fileprivate var topLeft: UICornerRadius?
    fileprivate var topRight: UICornerRadius?
    fileprivate var bottomLeft: UICornerRadius?
    fileprivate var bottomRight: UICornerRadius?
    fileprivate var isCapsule: Bool
    fileprivate var maxCapsuleRadius: Double?

    private init(
        topLeft: UICornerRadius? = nil,
        topRight: UICornerRadius? = nil,
        bottomLeft: UICornerRadius? = nil,
        bottomRight: UICornerRadius? = nil,
        isCapsule: Bool = false,
        maxCapsuleRadius: Double? = nil
    ) {
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomLeft = bottomLeft
        self.bottomRight = bottomRight
        self.isCapsule = isCapsule
        self.maxCapsuleRadius = maxCapsuleRadius
    }

    public static func corners(radius: UICornerRadius) -> UICornerConfiguration {
        UICornerConfiguration(topLeft: radius, topRight: radius, bottomLeft: radius, bottomRight: radius)
    }

    public static func corners(
        topLeftRadius: UICornerRadius? = nil,
        topRightRadius: UICornerRadius? = nil,
        bottomLeftRadius: UICornerRadius? = nil,
        bottomRightRadius: UICornerRadius? = nil
    ) -> UICornerConfiguration {
        UICornerConfiguration(
            topLeft: topLeftRadius,
            topRight: topRightRadius,
            bottomLeft: bottomLeftRadius,
            bottomRight: bottomRightRadius
        )
    }

    public static func uniformCorners(radius: UICornerRadius) -> UICornerConfiguration {
        corners(radius: radius)
    }

    public static func capsule(maximumRadius: Double? = nil) -> UICornerConfiguration {
        UICornerConfiguration(isCapsule: true, maxCapsuleRadius: maximumRadius)
    }

    public static func uniformEdges(topRadius: UICornerRadius, bottomRadius: UICornerRadius) -> Self {
        Self(topLeft: topRadius, topRight: topRadius, bottomLeft: bottomRadius, bottomRight: bottomRadius)
    }

    public static func uniformEdges(leftRadius: UICornerRadius, rightRadius: UICornerRadius) -> Self {
        Self(topLeft: leftRadius, topRight: rightRadius, bottomLeft: leftRadius, bottomRight: rightRadius)
    }

    public static func uniformTopRadius(_ radius: UICornerRadius, bottomLeftRadius: UICornerRadius? = nil,
                                        bottomRightRadius: UICornerRadius? = nil) -> Self {
        Self(topLeft: radius, topRight: radius, bottomLeft: bottomLeftRadius, bottomRight: bottomRightRadius)
    }

    public static func uniformBottomRadius(_ radius: UICornerRadius, topLeftRadius: UICornerRadius? = nil,
                                           topRightRadius: UICornerRadius? = nil) -> Self {
        Self(topLeft: topLeftRadius, topRight: topRightRadius, bottomLeft: radius, bottomRight: radius)
    }

    public static func uniformLeftRadius(_ radius: UICornerRadius, topRightRadius: UICornerRadius? = nil,
                                         bottomRightRadius: UICornerRadius? = nil) -> Self {
        Self(topLeft: radius, topRight: topRightRadius, bottomLeft: radius, bottomRight: bottomRightRadius)
    }

    public static func uniformRightRadius(_ radius: UICornerRadius, topLeftRadius: UICornerRadius? = nil,
                                          bottomLeftRadius: UICornerRadius? = nil) -> Self {
        Self(topLeft: topLeftRadius, topRight: radius, bottomLeft: bottomLeftRadius, bottomRight: radius)
    }
    fileprivate var hasConcentric: Bool {
        [topLeft, topRight, bottomLeft, bottomRight].contains { $0?.isConcentric == true }
    }
    fileprivate var needsDynamicLayout: Bool { isCapsule || hasConcentric }
}

private var cornerConfigKey: UInt8 = 0

@_silgen_name("encoreTrackCornerView17")
private func encoreTrackCornerView17(_ view: UnsafeRawPointer, _ dynamic: Bool)

@_silgen_name("encoreNudgeGlassRim17")
private func encoreNudgeGlassRim17(_ view: UnsafeRawPointer)

extension UIView {
    fileprivate func encoreApplyCornerConfiguration(_ newValue: UICornerConfiguration) {
        if layer.cornerCurve != .continuous { layer.cornerCurve = .continuous }
        if newValue.isCapsule {
            let half = min(bounds.width, bounds.height) * 0.5
            let raw = half > 0 ? half : 18.0
            let radius: CGFloat
            if let maxR = newValue.maxCapsuleRadius {
                radius = CGFloat(max(0, min(Double(raw), maxR)))
            } else {
                radius = raw
            }
            let all: CACornerMask = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            var changed = false
            if layer.cornerRadius != radius { layer.cornerRadius = radius; changed = true }
            if layer.maskedCorners != all { layer.maskedCorners = all; changed = true }
            if self is UIVisualEffectView && radius > 0 && !clipsToBounds { clipsToBounds = true }
            if changed { encoreNudgeGlassRim17(Unmanaged.passUnretained(self).toOpaque()) }
            return
        }
        // CALayer supports a corner mask but only one radius. Walk up to 3
        // ancestors to skip transparent contentView wrappers and read the
        // real outer card radius for containerConcentric corners.
        var mask: CACornerMask = []
        var largest: CGFloat = 0
        var inherited: CGFloat = 0
        var ancestor: UIView? = superview
        var relFrame = frame
        var outerBounds = superview?.bounds ?? frame
        for _ in 0..<3 {
            guard let parent = ancestor else { break }
            if parent.layer.cornerRadius > 0 {
                inherited = parent.layer.cornerRadius
                outerBounds = parent.bounds
                relFrame = convert(bounds, to: parent)
                break
            }
            ancestor = parent.superview
        }
        let left = relFrame.minX - outerBounds.minX, right = outerBounds.maxX - relFrame.maxX
        let top = relFrame.minY - outerBounds.minY, bottom = outerBounds.maxY - relFrame.maxY
        func apply(_ corner: UICornerRadius?, _ bit: CACornerMask, _ inset: CGFloat) {
            guard let corner else { return }
            var radius = CGFloat(corner.value)
            if corner.isConcentric {
                radius = max(radius, inherited > 0 ? max(0, inherited - max(0, inset)) : 12)
            }
            if radius > 0 {
                mask.insert(bit)
                largest = max(largest, radius)
            }
        }
        apply(newValue.topLeft, .layerMinXMinYCorner, min(top, left))
        apply(newValue.topRight, .layerMaxXMinYCorner, min(top, right))
        apply(newValue.bottomLeft, .layerMinXMaxYCorner, min(bottom, left))
        apply(newValue.bottomRight, .layerMaxXMaxYCorner, min(bottom, right))
        var changed = false
        if layer.cornerRadius != largest { layer.cornerRadius = largest; changed = true }
        if layer.maskedCorners != mask { layer.maskedCorners = mask; changed = true }
        if self is UIVisualEffectView && largest > 0 && !clipsToBounds { clipsToBounds = true }
        if changed { encoreNudgeGlassRim17(Unmanaged.passUnretained(self).toOpaque()) }
    }

    public var cornerConfiguration: UICornerConfiguration {
        get {
            (objc_getAssociatedObject(self, &cornerConfigKey) as? UICornerConfiguration)
                ?? .corners(radius: .fixed(Double(layer.cornerRadius)))
        }
        set {
            objc_setAssociatedObject(self, &cornerConfigKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            encoreTrackCornerView17(Unmanaged.passUnretained(self).toOpaque(), newValue.needsDynamicLayout)
            encoreApplyCornerConfiguration(newValue)
        }
    }
}

@_cdecl("encoreReapplyCornerConfiguration17")
public func encoreReapplyCornerConfiguration17(_ view: UIView) {
    guard let config = objc_getAssociatedObject(view, &cornerConfigKey) as? UICornerConfiguration else { return }
    view.encoreApplyCornerConfiguration(config)
}

// Older text views expose a single UTF-16 selection. Avoid applying stale
// ranges past the end of the document after an edit.
extension UITextView {
    public var selectedRanges: [NSRange] {
        get {
            let current = selectedRange
            return current.location == NSNotFound ? [] : [current]
        }
        set {
            guard let first = newValue.first, first.location != NSNotFound else {
                if selectedTextRange != nil { selectedTextRange = nil }
                return
            }
            let count = textStorage.length
            let start = min(max(0, first.location), count)
            let next = NSRange(location: start, length: min(max(0, first.length), count - start))
            // A redundant assignment can re-enter the editor's selection delegate
            // while it is handing off to a different document.
            if selectedRange != next { selectedRange = next }
        }
    }
}

@_silgen_name("encoreButtonGlassEffect17")
private func encoreButtonGlassEffect17(_ clear: Bool, _ prominent: Bool) -> UnsafeMutableRawPointer

@_silgen_name("encoreCopyTransitionEffect17")
private func copyTransitionEffect(_ effect: UnsafeMutableRawPointer, _ transition: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
@_silgen_name("encoreCopyButtonTransition17")
private func copyButtonTransition(_ effect: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?

// A glass configuration carries its transition in a copied background effect.
// Plain configurations keep the original system image replacement behavior.
extension UIButton.Configuration {
    // Construct glass button configurations through the public iOS 17 Swift
    // API backed by UIGlassEffect so UIButton's internal UIVisualEffectView
    // automatically receives EncoreGlassRim17's specular sheen and gradient rim.
    private static func encoreGlassConfiguration(
        _ base: UIButton.Configuration, clear: Bool, prominent: Bool
    ) -> UIButton.Configuration {
        var config = base
        config.cornerStyle = .capsule
        var background = config.background
        background.visualEffect = Unmanaged<UIVisualEffect>.fromOpaque(
            encoreButtonGlassEffect17(clear, prominent)
        ).takeRetainedValue()
        if !prominent {
            background.backgroundColor = .clear
        } else {
            background.backgroundColorTransformer = UIConfigurationColorTransformer { color in
                UIAccessibility.isReduceTransparencyEnabled ? color : color.withAlphaComponent(0.84)
            }
        }
        background.strokeWidth = 0
        background.strokeColor = nil
        config.background = background
        return config
    }

    @_silgen_name("$sSo8UIButtonC5UIKitE13ConfigurationV5glassAEyFZ")
    public static func encoreGlass() -> UIButton.Configuration {
        encoreGlassConfiguration(.gray(), clear: false, prominent: false)
    }

    @_silgen_name("$sSo8UIButtonC5UIKitE13ConfigurationV14prominentGlassAEyFZ")
    public static func encoreProminentGlass() -> UIButton.Configuration {
        encoreGlassConfiguration(.filled(), clear: false, prominent: true)
    }

    @_silgen_name("$sSo8UIButtonC5UIKitE13ConfigurationV10clearGlassAEyFZ")
    public static func encoreClearGlass() -> UIButton.Configuration {
        encoreGlassConfiguration(.plain(), clear: true, prominent: false)
    }

    @_silgen_name("$sSo8UIButtonC5UIKitE13ConfigurationV19prominentClearGlassAEyFZ")
    public static func encoreProminentClearGlass() -> UIButton.Configuration {
        encoreGlassConfiguration(.tinted(), clear: true, prominent: true)
    }

    // An extension in a separate module gets an extra module qualifier
    // for this nested UIKit type. Pin both accessors to the SDK spelling.
    public var encoreSymbolContentTransition: UISymbolContentTransition? {
        @_silgen_name("$sSo8UIButtonC5UIKitE13ConfigurationV23symbolContentTransitionSo08UISymboleF0CSgvg") get {
            guard let effect = background.visualEffect else { return nil }
            return withExtendedLifetime(effect) {
                guard let value = copyButtonTransition(Unmanaged.passUnretained(effect).toOpaque()) else { return nil }
                return Unmanaged<UISymbolContentTransition>.fromOpaque(value).takeRetainedValue()
            }
        }
        @_silgen_name("$sSo8UIButtonC5UIKitE13ConfigurationV23symbolContentTransitionSo08UISymboleF0CSgvs") set {
            var updated = background
            guard let effect = updated.visualEffect else { return }
            let result = withExtendedLifetime((effect, newValue)) {
                copyTransitionEffect(Unmanaged.passUnretained(effect).toOpaque(),
                                     newValue.map { Unmanaged.passUnretained($0).toOpaque() })
            }
            guard let result else { return }
            updated.visualEffect = Unmanaged<UIVisualEffect>.fromOpaque(result).takeRetainedValue()
            background = updated
        }
    }
}
