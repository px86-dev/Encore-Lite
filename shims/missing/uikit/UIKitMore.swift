// More of UIKit's Swift-only API of iOS 17 and 18, written against the SDK's UIKit (UIKitSwift.swift is the part that cannot be).
import ImageIO
import UIKit

// MARK: Reading pictures

public struct UIImageReader {
    public struct Configuration: Equatable {
        public var prefersHighDynamicRange = false
        public var preparesImagesForDisplay = false
        public var preferredThumbnailSize: CGSize = .zero
        public var pixelsPerInch: Double = 0
        public init() {}
    }
    public static let `default` = UIImageReader(configuration: Configuration())
    public let configuration: Configuration
    public init(configuration: Configuration) { self.configuration = configuration }

    public func image(contentsOf fileURL: URL) -> UIImage? { (try? Data(contentsOf: fileURL, options: .mappedIfSafe)).flatMap(image(data:)) }
    public func image(data: Data) -> UIImage? {
        let size = configuration.preferredThumbnailSize
        var made: UIImage?
        if size.width > 0, size.height > 0, let source = CGImageSourceCreateWithData(data as CFData, nil),
           let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                                       kCGImageSourceThumbnailMaxPixelSize: max(size.width, size.height) * UIScreen.main.scale] as CFDictionary) {
            made = UIImage(cgImage: small, scale: UIScreen.main.scale, orientation: .up)
        } else {
            made = configuration.pixelsPerInch > 0 ? UIImage(data: data, scale: configuration.pixelsPerInch / 72) : UIImage(data: data)
        }
        return configuration.preparesImagesForDisplay ? made?.preparingForDisplay() ?? made : made
    }
    public func image(contentsOf fileURL: URL) async -> UIImage? { await Task.detached { self.image(contentsOf: fileURL) as UIImage? }.value }
    public func image(data: Data) async -> UIImage? { await Task.detached { self.image(data: data) as UIImage? }.value }
}

// MARK: Buttons of glass (iOS 26)

// The closest looks that older systems have, in the shape of glass. Apps for iOS 26 call these without asking, and what a missing one
// "returned" was read as a button's configuration (the Windows App, issue 6). As functions, they have the names Apple's have in the type.
private func capsule(_ look: UIButton.Configuration) -> UIButton.Configuration { var look = look; look.cornerStyle = .capsule; return look }
@_silgen_name("$sSo8UIButtonC5UIKitE13ConfigurationV5glassAEyFZ") public func encoreGlassButton() -> UIButton.Configuration { capsule(.gray()) }
@_silgen_name("$sSo8UIButtonC5UIKitE13ConfigurationV14prominentGlassAEyFZ") public func encoreProminentGlassButton() -> UIButton.Configuration { capsule(.filled()) }
@_silgen_name("$sSo8UIButtonC5UIKitE13ConfigurationV10clearGlassAEyFZ") public func encoreClearGlassButton() -> UIButton.Configuration { capsule(.plain()) }
@_silgen_name("$sSo8UIButtonC5UIKitE13ConfigurationV19prominentClearGlassAEyFZ") public func encoreProminentClearGlassButton() -> UIButton.Configuration { capsule(.tinted()) }

// MARK: List rows

extension UIListContentConfiguration {
    public static func header() -> UIListContentConfiguration { .groupedHeader() }
    public static func footer() -> UIListContentConfiguration { .groupedFooter() }
    /// iOS 16 draws rows opaque.
    public var alpha: CGFloat { get { 1 } set {} }
}
extension UIListContentConfiguration.ImageProperties {
    // Nothing on iOS 16 draws an outline around a row's picture.
    public var strokeColor: UIColor? { get { nil } set {} }
    public var strokeColorTransformer: UIConfigurationColorTransformer? { get { nil } set {} }
    public func resolvedStrokeColor(for tintColor: UIColor) -> UIColor { tintColor }
    public var strokeWidth: CGFloat { get { 0 } set {} }
}

// MARK: Windows

public struct UISceneSessionActivationRequest: Hashable {
    public let role: UISceneSession.Role
    public let session: UISceneSession?
    public var userActivity: NSUserActivity?
    public var options: UIScene.ActivationRequestOptions?
    public init(role: UISceneSession.Role = .windowApplication, userActivity: NSUserActivity? = nil, options: UIScene.ActivationRequestOptions? = nil) {
        self.role = role
        session = nil
        self.userActivity = userActivity
        self.options = options
    }
    @MainActor public init(session: UISceneSession, userActivity: NSUserActivity? = nil, options: UIScene.ActivationRequestOptions? = nil) {
        role = session.role
        self.session = session
        self.userActivity = userActivity
        self.options = options
    }
}
extension UIApplication {
    @MainActor public func activateSceneSession(for request: UISceneSessionActivationRequest, errorHandler: ((any Error) -> Void)? = nil) {
        requestSceneSessionActivation(request.session, userActivity: request.userActivity, options: request.options, errorHandler: errorHandler)
    }
}
public protocol UIWindowScenePlacement: Hashable { func _makeBridgedPlacement() -> AnyObject? }
extension UIWindowScenePlacement { public func _makeBridgedPlacement() -> AnyObject? { nil } }
public struct UIWindowSceneStandardPlacement: UIWindowScenePlacement { public init() {} }
public struct UIWindowSceneProminentPlacement: UIWindowScenePlacement { public init() {} }
public struct UIWindowSceneReplacePlacement: UIWindowScenePlacement { public init() {} }
public struct UIWindowScenePushPlacement: UIWindowScenePlacement { public init() {} }
extension UIWindowScenePlacement where Self == UIWindowSceneStandardPlacement { public static func standard() -> Self { Self() } }
extension UIWindowScenePlacement where Self == UIWindowSceneProminentPlacement { public static func prominent() -> Self { Self() } }
private let placementKey = UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1)
extension UIWindowScene.ActivationRequestOptions {
    @MainActor public var placement: (any UIWindowScenePlacement)? {
        get { objc_getAssociatedObject(self, placementKey) as? any UIWindowScenePlacement }
        set { objc_setAssociatedObject(self, placementKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}

// MARK: Pictures as data

@_cdecl("UIImageHEICRepresentation") public func heic(_ image: UIImage) -> Unmanaged<NSData>? {
    guard let picture = image.cgImage ?? UIGraphicsImageRenderer(size: image.size).image(actions: { _ in image.draw(at: .zero) }).cgImage else { return nil }
    let data = NSMutableData()
    guard let target = CGImageDestinationCreateWithData(data, "public.heic" as CFString, 1, nil) else { return nil }
    let turned: [UIImage.Orientation: Int] = [.up: 1, .down: 3, .left: 8, .right: 6, .upMirrored: 2, .downMirrored: 4, .leftMirrored: 5, .rightMirrored: 7]
    CGImageDestinationAddImage(target, picture, [kCGImagePropertyOrientation: turned[image.imageOrientation] ?? 1] as CFDictionary)
    return CGImageDestinationFinalize(target) ? Unmanaged.passRetained(data).autorelease() : nil
}

// MARK: Traits

// UIKit has each of these once per kind of value; they all lead to the same storage (shims/trait-storage).
extension UITraitCollection {
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T.Value == CGFloat { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) where T.Value == CGFloat { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T.Value == CGFloat? { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) where T.Value == CGFloat? { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T.Value == Double { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) where T.Value == Double { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T.Value == Double? { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) where T.Value == Double? { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T.Value == Int { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) where T.Value == Int { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T.Value == Int? { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) where T.Value == Int? { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T.Value == Bool { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) where T.Value == Bool { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: _UICustomRawRepresentableTraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection { modifyingTraits { $0[trait] = value } }
    public convenience init<T: _UICustomRawRepresentableTraitDefinition>(_ trait: T.Type, value: T.Value) { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: _UICustomRawRepresentableTraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T._CustomRawValue == CGFloat { modifyingTraits { $0[trait] = value } }
    public convenience init<T: _UICustomRawRepresentableTraitDefinition>(_ trait: T.Type, value: T.Value) where T._CustomRawValue == CGFloat { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: _UICustomRawRepresentableTraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T._CustomRawValue == Double { modifyingTraits { $0[trait] = value } }
    public convenience init<T: _UICustomRawRepresentableTraitDefinition>(_ trait: T.Type, value: T.Value) where T._CustomRawValue == Double { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: _UICustomRawRepresentableTraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T._CustomRawValue == Int { modifyingTraits { $0[trait] = value } }
    public convenience init<T: _UICustomRawRepresentableTraitDefinition>(_ trait: T.Type, value: T.Value) where T._CustomRawValue == Int { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T.Value: RawRepresentable { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) where T.Value: RawRepresentable { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T.Value: RawRepresentable, T.Value.RawValue == CGFloat { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) where T.Value: RawRepresentable, T.Value.RawValue == CGFloat { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T.Value: RawRepresentable, T.Value.RawValue == Double { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) where T.Value: RawRepresentable, T.Value.RawValue == Double { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T.Value: RawRepresentable, T.Value.RawValue == Int { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) where T.Value: RawRepresentable, T.Value.RawValue == Int { self.init(mutations: { $0[trait] = value }) }
}
extension UIPresentationController {
    @discardableResult @MainActor public func registerForTraitChanges(_ traits: [UITrait], action: Selector) -> any UITraitChangeRegistration {
        // It has the traits of the view it presents.
        presentedViewController.registerForTraitChanges(traits, target: self, action: action)
    }
}
extension UIWindowScene {
    @discardableResult @MainActor public func registerForTraitChanges(_ traits: [UITrait], action: Selector) -> any UITraitChangeRegistration {
        (windows.first ?? UIWindow(windowScene: self)).registerForTraitChanges(traits, target: self, action: action)
    }
}
extension UIMutableTraits { public var listEnvironment: UIListEnvironment { get { .unspecified } set {} } }

// MARK: Shadows of rows

/// Kept, not drawn: iOS 16's rows have none.
public struct UIShadowProperties: Hashable, @unchecked Sendable {
    public var color: UIColor = .clear
    public var opacity: CGFloat = 0
    public var radius: CGFloat = 0
    public var offset: CGSize = .zero
    public var path: UIBezierPath?
    public static func == (a: Self, b: Self) -> Bool { a.color == b.color && a.opacity == b.opacity && a.radius == b.radius && a.offset == b.offset && a.path == b.path }
    public func hash(into hasher: inout Hasher) { hasher.combine(color); hasher.combine(opacity); hasher.combine(radius) }
}
extension UIBackgroundConfiguration {
    public var shadowProperties: EncoreUIKitMore::UIShadowProperties { get { .init() } set {} }
    public static func listHeader() -> UIBackgroundConfiguration { .listPlainHeaderFooter() }
    public static func listFooter() -> UIBackgroundConfiguration { .listPlainHeaderFooter() }
}

// A command with a second line. As a stand-in it was nil in the menus of apps that link it without asking (Clubhouse).
extension UICommand {
    @_silgen_name("$sSo9UICommandC5UIKitE5title8subtitle5image13selectedImage6action12propertyList10alternates20discoverabilityTitle10attributes5stateABSS_SSSgSo7UIImageCSgAQ10ObjectiveC8SelectorVypSgSaySo0A9AlternateCGANSo23UIMenuElementAttributesVSo0tU5StateVtcfC")
    public class func encoreMake(title: String, subtitle: String?, image: UIImage?, selectedImage: UIImage?, action: Selector, propertyList: Any?, alternates: [UICommandAlternate],
                                 discoverabilityTitle: String?, attributes: UIMenuElement.Attributes, state: UIMenuElement.State) -> UICommand {
        let command = UICommand(title: title, image: state == .on ? selectedImage ?? image : image, action: action, propertyList: propertyList, alternates: alternates,
                                discoverabilityTitle: discoverabilityTitle, attributes: attributes, state: state)
        command.subtitle = subtitle
        return command
    }
}
