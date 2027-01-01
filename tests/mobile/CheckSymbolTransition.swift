import Foundation
import Symbols

@main
struct TestSymbolTransition {
    static func main() throws {
        let options = SymbolEffectOptions.default.speed(2)
        let transition = UISymbolContentTransition(ReplaceSymbolEffect.replace, options: options)
        precondition(transition.options == options)
        precondition(transition.contentTransition is ReplaceSymbolEffect)
        precondition(transition.copy() as? UISymbolContentTransition === transition)
        let data = try NSKeyedArchiver.archivedData(withRootObject: transition, requiringSecureCoding: true)
        let decoded = try NSKeyedUnarchiver.unarchivedObject(ofClass: UISymbolContentTransition.self, from: data)
        precondition(decoded?.options == .default)
        precondition(decoded?.contentTransition is ReplaceSymbolEffect)
    }
}
