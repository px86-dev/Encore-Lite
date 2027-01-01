// UITraitListEnvironment as Swift has it: a type of its own beside the class in Traits17.m. Without it iOS 17 reads through nothing when an app
// registers for changes of the trait (Microsoft Teams). Like a trait of an app: nothing sets it. Module UIKit (module-abi-name).
import UIKit

public struct UITraitListEnvironment: UITraitDefinition {
    public static var defaultValue: UIListEnvironment { .unspecified }
    public static var name: String { "ListEnvironment" }
    public static var identifier: String { "UITraitListEnvironment" }
    public static var affectsColorAppearance: Bool { false }
    public static var _isPrivate: Bool { false }
    public static var _defaultValueRepresentsUnspecified: Bool { true }
}

// Those of iOS 26 and 27. Outlook registers for the first one as it opens (issue 330).
public struct UITraitTabAccessoryEnvironment: UITraitDefinition {
    public static var defaultValue: UITabAccessory.Environment { UITabAccessory.Environment(rawValue: 0)! }
    public static var name: String { "TabAccessoryEnvironment" }
    public static var identifier: String { "UITraitTabAccessoryEnvironment" }
    public static var affectsColorAppearance: Bool { false }
    public static var _isPrivate: Bool { false }
    public static var _defaultValueRepresentsUnspecified: Bool { true }
}
public struct UITraitResolvesNaturalAlignmentWithBaseWritingDirection: UITraitDefinition {
    public static var defaultValue: Bool? { nil }
    public static var name: String { "ResolvesNaturalAlignmentWithBaseWritingDirection" }
    public static var identifier: String { "UITraitResolvesNaturalAlignmentWithBaseWritingDirection" }
    public static var affectsColorAppearance: Bool { false }
    public static var _isPrivate: Bool { false }
    public static var _defaultValueRepresentsUnspecified: Bool { true }
}
public struct UITraitSystemPrefersReducedResourceUsage: UITraitDefinition {
    public static var defaultValue: Bool { false }
    public static var name: String { "SystemPrefersReducedResourceUsage" }
    public static var identifier: String { "UITraitSystemPrefersReducedResourceUsage" }
    public static var affectsColorAppearance: Bool { false }
    public static var _isPrivate: Bool { false }
    public static var _defaultValueRepresentsUnspecified: Bool { false }
}
public struct UITraitHDRHeadroomUsageLimit: UITraitDefinition {
    public static var defaultValue: UIHDRHeadroomUsageLimit { UIHDRHeadroomUsageLimit(rawValue: 0)! }
    public static var name: String { "HDRHeadroomUsageLimit" }
    public static var identifier: String { "UITraitHDRHeadroomUsageLimit" }
    public static var affectsColorAppearance: Bool { false }
    public static var _isPrivate: Bool { false }
    public static var _defaultValueRepresentsUnspecified: Bool { true }
}
public struct UITraitNavigationTitleAlignment: UITraitDefinition {
    public static var defaultValue: UINavigationItem.TitleAlignment { UINavigationItem.TitleAlignment(rawValue: 0)! }
    public static var name: String { "NavigationTitleAlignment" }
    public static var identifier: String { "UITraitNavigationTitleAlignment" }
    public static var affectsColorAppearance: Bool { false }
    public static var _isPrivate: Bool { false }
    public static var _defaultValueRepresentsUnspecified: Bool { true }
}
public struct UITraitSplitViewControllerLayoutEnvironment: UITraitDefinition {
    public static var defaultValue: UISplitViewController.LayoutEnvironment { UISplitViewController.LayoutEnvironment(rawValue: 0)! }
    public static var name: String { "SplitViewControllerLayoutEnvironment" }
    public static var identifier: String { "UITraitSplitViewControllerLayoutEnvironment" }
    public static var affectsColorAppearance: Bool { false }
    public static var _isPrivate: Bool { false }
    public static var _defaultValueRepresentsUnspecified: Bool { true }
}
