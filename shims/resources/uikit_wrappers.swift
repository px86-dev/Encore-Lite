import UIKit
import EncoreDTS

// UIImage(resource:) and UIColor(resource:). Both are allocating initializers for the caller: the class arrives as self, the
// resource is handed over, and an object comes back. A static function has the same shape, and unlike an initializer it can
// return the object that was found. Making a new one from its cgImage or cgColor loses what the original knows: that an icon
// is a template (ChatGPT's menu button in Dot stayed black in dark mode), and that a color has a dark version.
extension UIColor {
  @_silgen_name("$sSo7UIColorC5UIKitE8resourceAB21DeveloperToolsSupport13ColorResourceV_tcfC")
  public static func encoreMake(resource: __owned EncoreDTS.ColorResource) -> UIColor {
    UIColor(named: resource.name, in: resource.bundle, compatibleWith: nil) ?? .clear
  }
}

extension UIImage {
  @_silgen_name("$sSo7UIImageC5UIKitE8resourceAB21DeveloperToolsSupport13ImageResourceV_tcfC")
  public static func encoreMake(resource: __owned EncoreDTS.ImageResource) -> UIImage {
    if let image = localSymbol(resource) { return image }
    diagnoseAsset(resource, "uikit")
    return UIImage(named: resource.name, in: resource.bundle, compatibleWith: nil) ?? UIImage()
  }
}
