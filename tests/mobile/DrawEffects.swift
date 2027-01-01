// Compile against the SDK, then link against the compatibility implementation.
import Symbols

@inline(never)
private func check<T: SymbolEffect & IndefiniteSymbolEffect & TransitionSymbolEffect>(_ effect: T, _ expected: String) {
    let configuration = Mirror(reflecting: effect.configuration)
    precondition(configuration.descendant("encoreKind") as? String == expected)
}

@main
struct DrawEffects {
    static func main() {
        let on = DrawOnSymbolEffect.drawOn
        let off = DrawOffSymbolEffect.drawOff
        let layersOn = [on, on.byLayer, on.wholeSymbol, on.individually]
        let layersOff = [off, off.byLayer, off.wholeSymbol, off.individually]
        precondition(Set(layersOn).count == 4 && Set(layersOff).count == 4)
        for effect in layersOn {
            check(effect, "appear")
            precondition(effect.wholeSymbol == on.wholeSymbol)
        }
        for effect in layersOff {
            check(effect, "disappear")
            check(effect.reversed, "disappear")
            check(effect.nonReversed, "disappear")
            precondition(Set([effect, effect.reversed, effect.nonReversed]).count == 3)
            precondition(effect.reversed.nonReversed == effect.nonReversed)
            precondition(effect.nonReversed.reversed == effect.reversed)
            precondition(effect.reversed.byLayer == off.byLayer.reversed)
        }
        print("Draw effects: SDK calls, protocol conformances, variants and fallback configurations passed")
    }
}
