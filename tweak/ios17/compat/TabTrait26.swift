// UIKit 17 propagates custom traits through the view hierarchy. Keep the
// override on our shelf so a detached accessory inherits its next parent's
// traits. UITraitTabAccessoryEnvironment itself is declared in Traits17.swift.
import UIKit

@_cdecl("encoreTabEnvironment17")
public func encoreTabEnvironment17(_ traits: UITraitCollection) -> Int {
    Int(traits[UITraitTabAccessoryEnvironment.self].rawValue)
}

@MainActor @_cdecl("encoreMarkTabShelf17")
public func encoreMarkTabShelf17(_ shelf: UIView) {
    shelf.traitOverrides[UITraitTabAccessoryEnvironment.self] = .regular
}
