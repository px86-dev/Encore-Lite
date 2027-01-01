// Additions to types UIKit's iOS 16 Swift overlay already has. Apple's names are given explicitly.
import UIKit

extension UIBackgroundConfiguration {
    // iOS 18 adapts listCell() to UITraitListEnvironment, which iOS 17 lacks. Match
    // shims/mobile/NewerInitializers.m (+listCellConfiguration) and the grouped
    // UIListContentConfiguration header/footer defaults.
    @_silgen_name("$s5UIKit25UIBackgroundConfigurationV8listCellACyFZ")
    public static func encoreListCell() -> UIBackgroundConfiguration { .listGroupedCell() }
}
