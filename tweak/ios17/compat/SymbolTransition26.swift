// Module ABI UIKit. Use the same native Symbols values a 17.0 app uses.
// Keep this module separate from the newer UIKit overlay.
import Foundation
import Symbols

private final class TransitionPayload {
    let effect: any ContentTransitionSymbolEffect & SymbolEffect
    let options: SymbolEffectOptions
    init(_ effect: any ContentTransitionSymbolEffect & SymbolEffect, _ options: SymbolEffectOptions) {
        self.effect = effect
        self.options = options
    }
}

extension UISymbolContentTransition {
    public convenience init(_ effect: any ContentTransitionSymbolEffect & SymbolEffect,
                            options: SymbolEffectOptions) {
        self.init(encorePayload: TransitionPayload(effect, options))
    }
    public var contentTransition: any ContentTransitionSymbolEffect & SymbolEffect {
        if let stored = encorePayload as? TransitionPayload { return stored.effect }
        return ReplaceSymbolEffect.replace
    }
    public var options: SymbolEffectOptions {
        (encorePayload as? TransitionPayload)?.options ?? .default
    }
}
