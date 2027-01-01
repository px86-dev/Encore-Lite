// Replacing one symbol by another as iOS 18 does. iOS 17 has the plain replacement only. Module Symbols (module-abi-name).
import Symbols

private let plain: ReplaceSymbolEffect = .replace

// The same as properties of a value, which iOS 17 has; the compiler takes them for the static ones.
extension ReplaceSymbolEffect {
    @_silgen_name("$s7Symbols19ReplaceSymbolEffectV4upUpACvg") fileprivate func upUpOfIOS17() -> ReplaceSymbolEffect
    @_silgen_name("$s7Symbols19ReplaceSymbolEffectV6downUpACvg") fileprivate func downUpOfIOS17() -> ReplaceSymbolEffect
    @_silgen_name("$s7Symbols19ReplaceSymbolEffectV5offUpACvg") fileprivate func offUpOfIOS17() -> ReplaceSymbolEffect
}

extension ReplaceSymbolEffect {
    public static var upUp: ReplaceSymbolEffect { plain.upUpOfIOS17() }
    public static var downUp: ReplaceSymbolEffect { plain.downUpOfIOS17() }
    public static var offUp: ReplaceSymbolEffect { plain.offUpOfIOS17() }
    public struct MagicReplace: SymbolEffect, ContentTransitionSymbolEffect, Hashable, Sendable {
        let fallback: ReplaceSymbolEffect
        public var configuration: SymbolEffectConfiguration { fallback.configuration }
    }
    public func magic(fallback: ReplaceSymbolEffect) -> ReplaceSymbolEffect.EncoreSymbols17::MagicReplace { .init(fallback: fallback) }
}

// Keep a native configuration for SwiftUI and callers which require a
// UIKit completion context. The image-view adapter can also use our full
// direction or pulse variant before it is erased into the configuration.
protocol EncoreMovingSymbol17 {
    var motion17: EncoreMotion17 { get }
}

public struct WiggleSymbolEffect: SymbolEffect, IndefiniteSymbolEffect, DiscreteSymbolEffect, EncoreMovingSymbol17 {
    private var base: BounceSymbolEffect = .bounce
    private var direction: EncoreMotion17.Direction = .clockwise
    var motion17: EncoreMotion17 { .wiggle(direction) }
    private func pointing(_ direction: EncoreMotion17.Direction) -> Self {
        var result = self
        result.direction = direction
        switch direction {
        case .up: result.base = base.up
        case .down: result.base = base.down
        default: break
        }
        return result
    }
    public init() {}
    public var configuration: SymbolEffectConfiguration { base.configuration }
    public var clockwise: Self { pointing(.clockwise) }
    public var counterClockwise: Self { pointing(.counterClockwise) }
    public var left: Self { pointing(.left) }
    public var right: Self { pointing(.right) }
    public var up: Self { pointing(.up) }
    public var down: Self { pointing(.down) }
    public var forward: Self { pointing(.forward) }
    public var backward: Self { pointing(.backward) }
    public func custom(angle: Double) -> Self { pointing(.angle(angle.isFinite ? angle : 0)) }
    public var byLayer: Self { var c = self; c.base = base.byLayer; return c }
    public var wholeSymbol: Self { var c = self; c.base = base.wholeSymbol; return c }
}
public struct RotateSymbolEffect: SymbolEffect, IndefiniteSymbolEffect, DiscreteSymbolEffect, EncoreMovingSymbol17 {
    private var base: PulseSymbolEffect = .pulse
    private var positive = true
    var motion17: EncoreMotion17 { .rotate(clockwise: positive) }
    public init() {}
    public var configuration: SymbolEffectConfiguration { base.configuration }
    public var clockwise: Self { var c = self; c.positive = true; return c }
    public var counterClockwise: Self { var c = self; c.positive = false; return c }
    public var byLayer: Self { var c = self; c.base = base.byLayer; return c }
    public var wholeSymbol: Self { var c = self; c.base = base.wholeSymbol; return c }
}
public struct BreatheSymbolEffect: SymbolEffect, IndefiniteSymbolEffect, DiscreteSymbolEffect, EncoreMovingSymbol17 {
    private var base: PulseSymbolEffect = .pulse
    private var fades = false
    var motion17: EncoreMotion17 { .breathe(pulse: fades) }
    public init() {}
    public var configuration: SymbolEffectConfiguration { base.configuration }
    public var plain: Self { var c = self; c.fades = false; return c }
    public var pulse: Self { var c = self; c.fades = true; return c }
    public var byLayer: Self { var c = self; c.base = base.byLayer; return c }
    public var wholeSymbol: Self { var c = self; c.base = base.wholeSymbol; return c }
}
public struct DrawOnSymbolEffect: SymbolEffect, TransitionSymbolEffect {
    private var base: AppearSymbolEffect = .appear
    public init() {}
    public var configuration: SymbolEffectConfiguration { base.configuration }
    public var byLayer: Self { var c = self; c.base = base.byLayer; return c }
    public var wholeSymbol: Self { var c = self; c.base = base.wholeSymbol; return c }
    public var individually: Self { var c = self; c.base = base.byLayer; return c }
}
public struct DrawOffSymbolEffect: SymbolEffect, TransitionSymbolEffect {
    private var base: DisappearSymbolEffect = .disappear
    public init() {}
    public var configuration: SymbolEffectConfiguration { base.configuration }
    public var byLayer: Self { var c = self; c.base = base.byLayer; return c }
    public var wholeSymbol: Self { var c = self; c.base = base.wholeSymbol; return c }
    public var individually: Self { var c = self; c.base = base.byLayer; return c }
    public var nonReversed: Self { var c = self; c.base = base.up; return c }
    public var reversed: Self { var c = self; c.base = base.down; return c }
}
extension SymbolEffect where Self == DrawOnSymbolEffect {
    public static var drawOn: Self { Self() }
}
extension SymbolEffect where Self == DrawOffSymbolEffect {
    public static var drawOff: Self { Self() }
}
extension SymbolEffectOptions {
    public struct RepeatBehavior: Sendable {
        let count: Int?
        public static var continuous: Self { Self(count: nil) }
        public static func periodic(_ count: Int? = nil, delay: Double? = nil) -> Self { Self(count: count) }
    }
    public static func `repeat`(_ behavior: SymbolEffectOptions.EncoreSymbols17::RepeatBehavior) -> SymbolEffectOptions {
        behavior.count.map { SymbolEffectOptions.default.repeat($0) } ?? SymbolEffectOptions.default.repeating
    }
    public func `repeat`(_ behavior: SymbolEffectOptions.EncoreSymbols17::RepeatBehavior) -> SymbolEffectOptions { behavior.count.map { self.repeat($0) } ?? self.repeating }
}
