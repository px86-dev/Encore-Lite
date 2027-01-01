// Symbols.framework (iOS 17), whose types describe the animations of SF Symbols. iOS 16 cannot animate a symbol's layers;
// swiftui/SymbolEffects.swift and uikit/SymbolEffects.swift move the whole image instead, from the configuration's values.
//
// Module Symbols, so every type has Apple's name.

public protocol SymbolEffect: Hashable, Sendable {
    var configuration: SymbolEffectConfiguration { get }
}

public struct SymbolEffectConfiguration: Hashable, Sendable {
    /// The name of the effect and of the variant asked for; "" when none was.
    public let encoreKind: String
    public let encoreVariant: String
    public let encoreAngle: Double
}

public struct PulseSymbolEffect: SymbolEffect {
    var variant = ""
    public init() {}
    public var byLayer: Self { self }
    public var wholeSymbol: Self { self }
    public var configuration: SymbolEffectConfiguration {
        SymbolEffectConfiguration(encoreKind: "pulse", encoreVariant: variant, encoreAngle: 0)
    }
}
public struct BounceSymbolEffect: SymbolEffect {
    var variant = ""
    public init() {}
    public var up: Self { var copy = self; copy.variant = "up"; return copy }
    public var down: Self { var copy = self; copy.variant = "down"; return copy }
    public var byLayer: Self { self }
    public var wholeSymbol: Self { self }
    public var configuration: SymbolEffectConfiguration {
        SymbolEffectConfiguration(encoreKind: "bounce", encoreVariant: variant, encoreAngle: 0)
    }
}
public struct VariableColorSymbolEffect: SymbolEffect {
    var variant = ""
    public init() {}
    public var reversing: Self { var copy = self; copy.variant = "reversing"; return copy }
    public var nonReversing: Self { var copy = self; copy.variant = "nonReversing"; return copy }
    public var cumulative: Self { var copy = self; copy.variant = "cumulative"; return copy }
    public var iterative: Self { var copy = self; copy.variant = "iterative"; return copy }
    public var hideInactiveLayers: Self { var copy = self; copy.variant = "hideInactiveLayers"; return copy }
    public var dimInactiveLayers: Self { var copy = self; copy.variant = "dimInactiveLayers"; return copy }
    public var configuration: SymbolEffectConfiguration {
        SymbolEffectConfiguration(encoreKind: "variableColor", encoreVariant: variant, encoreAngle: 0)
    }
}
public struct ScaleSymbolEffect: SymbolEffect {
    var variant = ""
    public init() {}
    public var up: Self { var copy = self; copy.variant = "up"; return copy }
    public var down: Self { var copy = self; copy.variant = "down"; return copy }
    public var byLayer: Self { self }
    public var wholeSymbol: Self { self }
    public var configuration: SymbolEffectConfiguration {
        SymbolEffectConfiguration(encoreKind: "scale", encoreVariant: variant, encoreAngle: 0)
    }
}
public struct AppearSymbolEffect: SymbolEffect {
    var variant = ""
    public init() {}
    public var up: Self { var copy = self; copy.variant = "up"; return copy }
    public var down: Self { var copy = self; copy.variant = "down"; return copy }
    public var byLayer: Self { self }
    public var wholeSymbol: Self { self }
    public var configuration: SymbolEffectConfiguration {
        SymbolEffectConfiguration(encoreKind: "appear", encoreVariant: variant, encoreAngle: 0)
    }
}
public struct DisappearSymbolEffect: SymbolEffect {
    var variant = ""
    public init() {}
    public var up: Self { var copy = self; copy.variant = "up"; return copy }
    public var down: Self { var copy = self; copy.variant = "down"; return copy }
    public var byLayer: Self { self }
    public var wholeSymbol: Self { self }
    public var configuration: SymbolEffectConfiguration {
        SymbolEffectConfiguration(encoreKind: "disappear", encoreVariant: variant, encoreAngle: 0)
    }
}

// iOS 26 can draw a symbol one stroke at a time. Keep the layer and direction choices for equality,
// but use the existing whole-image effects. Reversing the stroke order still hides the symbol.
private enum DrawLayerBehavior: Hashable, Sendable { case byLayer, wholeSymbol, individually }

public struct DrawOnSymbolEffect: SymbolEffect, IndefiniteSymbolEffect, TransitionSymbolEffect {
    private var layerBehavior: DrawLayerBehavior?
    public init() {}
    public var byLayer: Self { var copy = self; copy.layerBehavior = .byLayer; return copy }
    public var wholeSymbol: Self { var copy = self; copy.layerBehavior = .wholeSymbol; return copy }
    public var individually: Self { var copy = self; copy.layerBehavior = .individually; return copy }
    public var configuration: SymbolEffectConfiguration { AppearSymbolEffect().configuration }
}
public struct DrawOffSymbolEffect: SymbolEffect, IndefiniteSymbolEffect, TransitionSymbolEffect {
    private var layerBehavior: DrawLayerBehavior?
    private var isReversed: Bool?
    public init() {}
    public var byLayer: Self { var copy = self; copy.layerBehavior = .byLayer; return copy }
    public var wholeSymbol: Self { var copy = self; copy.layerBehavior = .wholeSymbol; return copy }
    public var individually: Self { var copy = self; copy.layerBehavior = .individually; return copy }
    public var reversed: Self { var copy = self; copy.isReversed = true; return copy }
    public var nonReversed: Self { var copy = self; copy.isReversed = false; return copy }
    public var configuration: SymbolEffectConfiguration { DisappearSymbolEffect().configuration }
}

public struct ReplaceSymbolEffect: SymbolEffect {
    var variant = ""
    public init() {}
    public var downUp: Self { var copy = self; copy.variant = "downUp"; return copy }
    public var upUp: Self { var copy = self; copy.variant = "upUp"; return copy }
    public var offUp: Self { var copy = self; copy.variant = "offUp"; return copy }
    public var byLayer: Self { self }
    public var wholeSymbol: Self { self }
    public var configuration: SymbolEffectConfiguration {
        SymbolEffectConfiguration(encoreKind: "replace", encoreVariant: variant, encoreAngle: 0)
    }
}
public struct AutomaticSymbolEffect: SymbolEffect {
    var variant = ""
    public init() {}
    public var configuration: SymbolEffectConfiguration {
        SymbolEffectConfiguration(encoreKind: "automatic", encoreVariant: variant, encoreAngle: 0)
    }
}
public struct WiggleSymbolEffect: SymbolEffect {
    var variant = ""
    var angle = 0.0
    public init() {}
    public var clockwise: Self { var copy = self; copy.variant = "clockwise"; return copy }
    public var counterClockwise: Self { var copy = self; copy.variant = "counterClockwise"; return copy }
    public var left: Self { var copy = self; copy.variant = "left"; return copy }
    public var right: Self { var copy = self; copy.variant = "right"; return copy }
    public var up: Self { var copy = self; copy.variant = "up"; return copy }
    public var down: Self { var copy = self; copy.variant = "down"; return copy }
    public var forward: Self { var copy = self; copy.variant = "forward"; return copy }
    public var backward: Self { var copy = self; copy.variant = "backward"; return copy }
    public var byLayer: Self { self }
    public var wholeSymbol: Self { self }
    public func custom(angle: Double) -> Self { var copy = self; copy.variant = "custom"; copy.angle = angle; return copy }
    public var configuration: SymbolEffectConfiguration {
        SymbolEffectConfiguration(encoreKind: "wiggle", encoreVariant: variant, encoreAngle: angle)
    }
}
public struct RotateSymbolEffect: SymbolEffect {
    var variant = ""
    public init() {}
    public var clockwise: Self { var copy = self; copy.variant = "clockwise"; return copy }
    public var counterClockwise: Self { var copy = self; copy.variant = "counterClockwise"; return copy }
    public var byLayer: Self { self }
    public var wholeSymbol: Self { self }
    public var configuration: SymbolEffectConfiguration {
        SymbolEffectConfiguration(encoreKind: "rotate", encoreVariant: variant, encoreAngle: 0)
    }
}
public struct BreatheSymbolEffect: SymbolEffect {
    var variant = ""
    public init() {}
    public var pulse: Self { var copy = self; copy.variant = "pulse"; return copy }
    public var plain: Self { var copy = self; copy.variant = "plain"; return copy }
    public var byLayer: Self { self }
    public var wholeSymbol: Self { self }
    public var configuration: SymbolEffectConfiguration {
        SymbolEffectConfiguration(encoreKind: "breathe", encoreVariant: variant, encoreAngle: 0)
    }
}

extension ReplaceSymbolEffect {
    public struct MagicReplace: SymbolEffect {
        let fallback: ReplaceSymbolEffect
        public var configuration: SymbolEffectConfiguration { fallback.configuration }
    }
    public func magic(fallback: ReplaceSymbolEffect) -> MagicReplace { MagicReplace(fallback: fallback) }
    public static var downUp: ReplaceSymbolEffect { ReplaceSymbolEffect().downUp }
    public static var upUp: ReplaceSymbolEffect { ReplaceSymbolEffect().upUp }
    public static var offUp: ReplaceSymbolEffect { ReplaceSymbolEffect().offUp }
}

public struct SymbolEffectOptions: Hashable, Sendable {
    public private(set) var encoreSpeed = 1.0
    /// nil: as often as the effect does by itself.
    public private(set) var encoreRepeats: Int?
    public private(set) var encoreDelay: Double?
    public private(set) var encoreForever = false

    public static var `default`: Self { Self() }
    public static func speed(_ speed: Double) -> Self { Self().speed(speed) }
    public func speed(_ speed: Double) -> Self { var copy = self; copy.encoreSpeed = speed; return copy }
    public static func `repeat`(_ count: Int?) -> Self { Self().repeat(count) }
    public func `repeat`(_ count: Int?) -> Self {
        var copy = self
        copy.encoreRepeats = count
        copy.encoreForever = count == nil
        return copy
    }
    public static var repeating: Self { Self().repeating }
    public var repeating: Self { self.repeat(nil as Int?) }
    public static var nonRepeating: Self { Self().nonRepeating }
    public var nonRepeating: Self { self.repeat(1 as Int?) }

    public struct RepeatBehavior: Sendable {
        let count: Int?
        let delay: Double?
        public static var periodic: Self { Self(count: nil, delay: nil) }
        public static func periodic(_ count: Int? = nil, delay: Double? = nil) -> Self { Self(count: count, delay: delay) }
        public static var continuous: Self { Self(count: nil, delay: 0) }
    }
    public static func `repeat`(_ behavior: RepeatBehavior) -> Self { Self().repeat(behavior) }
    public func `repeat`(_ behavior: RepeatBehavior) -> Self {
        var copy = self.repeat(behavior.count)
        copy.encoreDelay = behavior.delay
        return copy
    }
}

// Marker protocols: conformances leave no symbol, they only let a generic signature name them.
@_marker public protocol TransitionSymbolEffect {}
@_marker public protocol ContentTransitionSymbolEffect {}
@_marker public protocol IndefiniteSymbolEffect {}
@_marker public protocol DiscreteSymbolEffect {}
