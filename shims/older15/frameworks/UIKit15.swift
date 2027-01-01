// The Swift names of what Methods15.m, Classes15.m and EditMenu15.m give iOS 15.
import UIKit

extension UIApplication {
    // The page of the app in Settings; iOS 15 has none of its own for notifications.
    @_silgen_name("$sSo13UIApplicationC5UIKitE33openNotificationSettingsURLStringSSvgZ")
    public class func encoreNotificationSettings() -> String { UIApplication.openSettingsURLString }
}
extension UIEditMenuConfiguration {
    @_silgen_name("$sSo23UIEditMenuConfigurationC5UIKitE10identifier11sourcePointABs11AnyHashableVSg_So7CGPointVtcfC")
    public class func encoreMake(identifier: AnyHashable?, sourcePoint: CGPoint) -> UIEditMenuConfiguration {
        typealias Make = @convention(c) (AnyClass, Selector, AnyObject?, CGPoint) -> UIEditMenuConfiguration
        let selector = NSSelectorFromString("configurationWithIdentifier:sourcePoint:")
        let name = identifier.map { ($0.base as? NSString) ?? NSString(string: "\($0.base)") }
        return unsafeBitCast(method_getImplementation(class_getClassMethod(UIEditMenuConfiguration.self, selector)!), to: Make.self)(UIEditMenuConfiguration.self, selector, name, sourcePoint)
    }
    @_silgen_name("$sSo23UIEditMenuConfigurationC5UIKitE10identifiers11AnyHashableVvg")
    public func encoreIdentifier() -> AnyHashable { (value(forKey: "identifier") as? NSObject) ?? NSNull() }
}
extension UIPasteControl.Configuration {
    @_silgen_name("$sSo27UIPasteControlConfigurationC5UIKitE11cornerStyleSo8UIButtonCACE0C0V06CornerF0Ovs")
    public func encoreSetCornerStyle(_ style: UIButton.Configuration.CornerStyle) {
        let value: Int
        switch style {
        case .fixed: value = -1
        case .small: value = 1
        case .medium: value = 2
        case .large: value = 3
        case .capsule: value = 4
        default: value = 0
        }
        setValue(value, forKey: "cornerStyle")
    }
}
extension UISheetPresentationController.Detent {
    public typealias EncoreResolver = (any UISheetPresentationControllerDetentResolutionContext) -> CGFloat?
    @_silgen_name("$sSo35UISheetPresentationControllerDetentC5UIKitE6custom10identifier8resolverABSo0abcD10IdentifieraSg_12CoreGraphics7CGFloatVSgSo0abcD17ResolutionContext_pctFZ")
    public class func encoreCustom(identifier: UISheetPresentationController.Detent.Identifier?, resolver: @escaping EncoreResolver) -> UISheetPresentationController.Detent {
        typealias Make = @convention(c) (AnyClass, Selector, NSString?, @escaping @convention(block) (AnyObject) -> CGFloat) -> UISheetPresentationController.Detent
        let selector = NSSelectorFromString("customDetentWithIdentifier:resolver:")
        guard let method = class_getClassMethod(UISheetPresentationController.Detent.self, selector) else { return .medium() }
        return unsafeBitCast(method_getImplementation(method), to: Make.self)(UISheetPresentationController.Detent.self, selector, identifier.map { $0.rawValue as NSString }) {
            resolver(unsafeBitCast($0, to: (any UISheetPresentationControllerDetentResolutionContext).self)) ?? .greatestFiniteMagnitude
        }
    }
    @_silgen_name("$sSo35UISheetPresentationControllerDetentC5UIKitE13resolvedValue2in12CoreGraphics7CGFloatVSgSo0abcD17ResolutionContext_p_tF")
    public func encoreResolved(in context: any UISheetPresentationControllerDetentResolutionContext) -> CGFloat? {
        typealias Ask = @convention(c) (AnyObject, Selector, AnyObject) -> CGFloat
        let selector = NSSelectorFromString("resolvedValueInContext:")
        guard let method = class_getInstanceMethod(UISheetPresentationController.Detent.self, selector) else { return nil }
        let value = unsafeBitCast(method_getImplementation(method), to: Ask.self)(self, selector, context)
        return value == .greatestFiniteMagnitude ? nil : value
    }
}
extension UIMenu {
    @_silgen_name("$sSo6UIMenuC5UIKitE5title8subtitle5image10identifier7options20preferredElementSize8childrenABSS_SSSgSo7UIImageCSgSo0A10IdentifieraSgSo0A7OptionsVSo0aiJ0VSaySo0aI0CGtcfC")
    public class func encoreMake(title: String, subtitle: String?, image: UIImage?, identifier: UIMenu.Identifier?, options: UIMenu.Options, size: UIMenu.ElementSize, children: [UIMenuElement]) -> UIMenu {
        let menu = UIMenu(title: title, image: image, identifier: identifier, options: options, children: children)
        menu.subtitle = subtitle
        return menu
    }
}
extension UIContentView {
    @_silgen_name("$s5UIKit13UIContentViewPAAE8supportsySbAA0B13Configuration_pF")
    public func encoreSupports(_ configuration: any UIContentConfiguration) -> Bool { type(of: configuration) == type(of: self.configuration) }
    @_silgen_name("$s5UIKit13UIContentViewP8supportsySbAA0B13Configuration_pFTj")
    public func encoreSupportsAsked(_ configuration: any UIContentConfiguration) -> Bool { type(of: configuration) == type(of: self.configuration) }
}
extension UIButton.Configuration {
    public enum Indicator: Hashable, Sendable { case automatic, none, popup }
    // iOS 15 draws none.
    public var indicator: UIButton.Configuration.EncoreUIKit15::Indicator { get { .automatic } set {} }
}
extension UICollectionViewCell {
    public func defaultBackgroundConfiguration() -> UIBackgroundConfiguration { .listPlainCell() }
}
extension UITableViewCell {
    public func defaultBackgroundConfiguration() -> UIBackgroundConfiguration { .listPlainCell() }
}
extension UIBarButtonItemGroup {
    public class func fixedGroup(representativeItem: UIBarButtonItem? = nil, items: [UIBarButtonItem]) -> UIBarButtonItemGroup {
        UIBarButtonItemGroup(barButtonItems: items, representativeItem: representativeItem)
    }
    public class func movableGroup(customizationIdentifier: String, representativeItem: UIBarButtonItem? = nil, items: [UIBarButtonItem]) -> UIBarButtonItemGroup {
        UIBarButtonItemGroup(barButtonItems: items, representativeItem: representativeItem)
    }
    public class func optionalGroup(customizationIdentifier: String, isInDefaultCustomization: Bool = true, representativeItem: UIBarButtonItem? = nil, items: [UIBarButtonItem]) -> UIBarButtonItemGroup {
        UIBarButtonItemGroup(barButtonItems: items, representativeItem: representativeItem)
    }
}
extension UICalendarView.Decoration {
    public class func `default`(color: UIColor? = nil, size: UICalendarView.DecorationSize = .medium) -> UICalendarView.Decoration { UICalendarView.Decoration(customViewProvider: { UIView() }) }
    public class func image(_ image: UIImage?, color: UIColor? = nil, size: UICalendarView.DecorationSize = .medium) -> UICalendarView.Decoration { UICalendarView.Decoration(customViewProvider: { UIView() }) }
}
// Constructors that apps link without asking. As stand-ins they gave nothing: a button that is nil, and pictures that are not there.
extension UIBarButtonItem {
    @_silgen_name("$sSo15UIBarButtonItemC5UIKitE5title5image6target6action4menuABSSSg_So7UIImageCSgyXlSg10ObjectiveC8SelectorVSgSo6UIMenuCSgtcfC")
    public class func encoreMake(title: String?, image: UIImage?, target: AnyObject?, action: Selector?, menu: UIMenu?) -> UIBarButtonItem {
        let item = UIBarButtonItem(title: title, image: image, primaryAction: nil, menu: menu)
        item.target = target
        item.action = action
        return item
    }
}
extension UIImage {
    // Symbols are drawn whole: iOS 15 knows no value for them.
    @_silgen_name("$sSo7UIImageC5UIKitE10systemName13variableValue13configurationABSgSS_SdSo0A13ConfigurationCSgtcfC")
    public class func encoreSymbol(systemName: String, variableValue: Double, configuration: UIImage.Configuration?) -> UIImage? {
        UIImage(systemName: systemName, withConfiguration: configuration)
    }
    @_silgen_name("$sSo7UIImageC5UIKitE5named2in13variableValue13configurationABSgSS_So8NSBundleCSgSdSo0A13ConfigurationCSgtcfC")
    public class func encoreNamed(named: String, in bundle: Bundle?, variableValue: Double, configuration: UIImage.Configuration?) -> UIImage? {
        UIImage(named: named, in: bundle, with: configuration)
    }
}
