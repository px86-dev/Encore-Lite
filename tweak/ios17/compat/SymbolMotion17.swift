// Keep native UIKit dispatch for native effects, completion contexts, modified
// timing we cannot read on 17, and views without a symbol image.
import UIKit
import Symbols
import QuartzCore

@MainActor private enum ImageMotion17 {
    static func stop(_ view: UIImageView?) {
        for key in ["encore.rotate", "encore.wiggle", "encore.breathe"] {
            view?.layer.removeAnimation(forKey: key)
        }
    }

    static func apply(_ effect: Any, to image: UIImageView?, options: SymbolEffectOptions,
                      animated: Bool, indefinite: Bool, removing: Bool, hasCompletion: Bool) -> Bool {
        guard let image, let motion = (effect as? EncoreMovingSymbol17)?.motion17 else { return false }
        let layer = image.layer
        layer.removeAnimation(forKey: motion.name)
        // Remove native fallback effects too, including those installed before reuse.
        guard !removing, !hasCompletion, image.image?.isSymbolImage == true else { return false }
        guard animated, !UIAccessibility.isReduceMotionEnabled else { return true }
        let repeats: Bool
        if options == .default { repeats = indefinite }
        else if options == .repeating { repeats = true }
        else if options == .nonRepeating { repeats = false }
        else { return false }

        let group = CAAnimationGroup()
        group.duration = motion.seconds
        group.repeatCount = repeats ? .infinity : 0
        let side = min(image.bounds.width, image.bounds.height)
        let rtl = image.effectiveUserInterfaceLayoutDirection == .rightToLeft
        group.animations = motion.channels(side: Double(side), rtl: rtl).map { channel in
            let animation = CAKeyframeAnimation(keyPath: channel.key)
            animation.values = channel.values.map { NSNumber(value: $0) }
            animation.isAdditive = true
            animation.duration = group.duration
            if channel.values.count > 2 { animation.calculationMode = .cubic }
            return animation
        }
        layer.add(group, forKey: motion.name)
        if objc_getAssociatedObject(image, &Self.observationKey) == nil {
            objc_setAssociatedObject(image, &Self.observationKey, ReduceMotionObserver17(image), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        return true
    }
    private static var observationKey: UInt8 = 0
}

private final class ReduceMotionObserver17 {
    private var token: NSObjectProtocol?
    @MainActor init(_ image: UIImageView) {
        token = NotificationCenter.default.addObserver(forName: UIAccessibility.reduceMotionStatusDidChangeNotification,
                                                       object: nil, queue: .main) { [weak image] _ in
            Task { @MainActor in
                if UIAccessibility.isReduceMotionEnabled { ImageMotion17.stop(image) }
            }
        }
    }
    deinit { if let token { NotificationCenter.default.removeObserver(token) } }
}

extension UIBarButtonItem {
    fileprivate var encoreSymbolView17: UIImageView? {
        (customView as? UIImageView) ?? (customView as? UIButton)?.imageView
    }
}

extension UIImageView {
    @_silgen_name("$encoreImageAddIndefinite17")
    @MainActor public func encoreImageAddIndefinite17(_ effect: some SymbolEffect & IndefiniteSymbolEffect,
        options: SymbolEffectOptions, animated: Bool, completion: UISymbolEffectCompletion?) {
        if !ImageMotion17.apply(effect, to: self, options: options, animated: animated,
            indefinite: true, removing: false, hasCompletion: completion != nil) {
            addSymbolEffect(effect, options: options, animated: animated, completion: completion)
        }
    }
    @_silgen_name("$encoreImageAddDiscreteIndefinite17")
    @MainActor public func encoreImageAddDiscreteIndefinite17(_ effect: some SymbolEffect & DiscreteSymbolEffect & IndefiniteSymbolEffect,
        options: SymbolEffectOptions, animated: Bool, completion: UISymbolEffectCompletion?) {
        if !ImageMotion17.apply(effect, to: self, options: options, animated: animated,
            indefinite: false, removing: false, hasCompletion: completion != nil) {
            addSymbolEffect(effect, options: options, animated: animated, completion: completion)
        }
    }
    @_silgen_name("$encoreImageAddDiscrete17")
    @MainActor public func encoreImageAddDiscrete17(_ effect: some SymbolEffect & DiscreteSymbolEffect,
        options: SymbolEffectOptions, animated: Bool, completion: UISymbolEffectCompletion?) {
        if !ImageMotion17.apply(effect, to: self, options: options, animated: animated,
            indefinite: false, removing: false, hasCompletion: completion != nil) {
            addSymbolEffect(effect, options: options, animated: animated, completion: completion)
        }
    }
    @_silgen_name("$encoreImageRemoveIndefinite17")
    @MainActor public func encoreImageRemoveIndefinite17(_ effect: some SymbolEffect & IndefiniteSymbolEffect,
        options: SymbolEffectOptions, animated: Bool, completion: UISymbolEffectCompletion?) {
        if !ImageMotion17.apply(effect, to: self, options: options, animated: animated,
            indefinite: true, removing: true, hasCompletion: completion != nil) {
            removeSymbolEffect(ofType: effect, options: options, animated: animated, completion: completion)
        }
    }
    @_silgen_name("$encoreImageRemoveDiscreteIndefinite17")
    @MainActor public func encoreImageRemoveDiscreteIndefinite17(_ effect: some SymbolEffect & DiscreteSymbolEffect & IndefiniteSymbolEffect,
        options: SymbolEffectOptions, animated: Bool, completion: UISymbolEffectCompletion?) {
        if !ImageMotion17.apply(effect, to: self, options: options, animated: animated,
            indefinite: false, removing: true, hasCompletion: completion != nil) {
            removeSymbolEffect(ofType: effect, options: options, animated: animated, completion: completion)
        }
    }
    @_silgen_name("$encoreImageRemoveDiscrete17")
    @MainActor public func encoreImageRemoveDiscrete17(_ effect: some SymbolEffect & DiscreteSymbolEffect,
        options: SymbolEffectOptions, animated: Bool, completion: UISymbolEffectCompletion?) {
        if !ImageMotion17.apply(effect, to: self, options: options, animated: animated,
            indefinite: false, removing: true, hasCompletion: completion != nil) {
            removeSymbolEffect(ofType: effect, options: options, animated: animated, completion: completion)
        }
    }
    @_silgen_name("$encoreImageClear17")
    @MainActor public func encoreImageClear17(options: SymbolEffectOptions, animated: Bool) {
        ImageMotion17.stop(self)
        removeAllSymbolEffects(options: options, animated: animated)
    }
}

extension UIBarButtonItem {
    @_silgen_name("$encoreBarAddIndefinite17")
    @MainActor public func encoreBarAddIndefinite17(_ effect: some SymbolEffect & IndefiniteSymbolEffect,
        options: SymbolEffectOptions, animated: Bool) {
        if !ImageMotion17.apply(effect, to: encoreSymbolView17, options: options, animated: animated,
            indefinite: true, removing: false, hasCompletion: false) {
            addSymbolEffect(effect, options: options, animated: animated)
        }
    }
    @_silgen_name("$encoreBarAddDiscreteIndefinite17")
    @MainActor public func encoreBarAddDiscreteIndefinite17(_ effect: some SymbolEffect & DiscreteSymbolEffect & IndefiniteSymbolEffect,
        options: SymbolEffectOptions, animated: Bool) {
        if !ImageMotion17.apply(effect, to: encoreSymbolView17, options: options, animated: animated,
            indefinite: false, removing: false, hasCompletion: false) {
            addSymbolEffect(effect, options: options, animated: animated)
        }
    }
    @_silgen_name("$encoreBarAddDiscrete17")
    @MainActor public func encoreBarAddDiscrete17(_ effect: some SymbolEffect & DiscreteSymbolEffect,
        options: SymbolEffectOptions, animated: Bool) {
        if !ImageMotion17.apply(effect, to: encoreSymbolView17, options: options, animated: animated,
            indefinite: false, removing: false, hasCompletion: false) {
            addSymbolEffect(effect, options: options, animated: animated)
        }
    }
    @_silgen_name("$encoreBarRemoveIndefinite17")
    @MainActor public func encoreBarRemoveIndefinite17(_ effect: some SymbolEffect & IndefiniteSymbolEffect,
        options: SymbolEffectOptions, animated: Bool) {
        if !ImageMotion17.apply(effect, to: encoreSymbolView17, options: options, animated: animated,
            indefinite: true, removing: true, hasCompletion: false) {
            removeSymbolEffect(ofType: effect, options: options, animated: animated)
        }
    }
    @_silgen_name("$encoreBarRemoveDiscreteIndefinite17")
    @MainActor public func encoreBarRemoveDiscreteIndefinite17(_ effect: some SymbolEffect & DiscreteSymbolEffect & IndefiniteSymbolEffect,
        options: SymbolEffectOptions, animated: Bool) {
        if !ImageMotion17.apply(effect, to: encoreSymbolView17, options: options, animated: animated,
            indefinite: false, removing: true, hasCompletion: false) {
            removeSymbolEffect(ofType: effect, options: options, animated: animated)
        }
    }
    @_silgen_name("$encoreBarRemoveDiscrete17")
    @MainActor public func encoreBarRemoveDiscrete17(_ effect: some SymbolEffect & DiscreteSymbolEffect,
        options: SymbolEffectOptions, animated: Bool) {
        if !ImageMotion17.apply(effect, to: encoreSymbolView17, options: options, animated: animated,
            indefinite: false, removing: true, hasCompletion: false) {
            removeSymbolEffect(ofType: effect, options: options, animated: animated)
        }
    }
    @_silgen_name("$encoreBarClear17")
    @MainActor public func encoreBarClear17(options: SymbolEffectOptions, animated: Bool) {
        ImageMotion17.stop(encoreSymbolView17)
        removeAllSymbolEffects(options: options, animated: animated)
    }
}
