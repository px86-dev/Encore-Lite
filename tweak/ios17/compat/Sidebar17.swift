import UIKit

// Keep application-provided configuration attached to the same sidebar object.
// UIKit 17 shows destinations on the tab bar and has no sidebar host.
private let cellsHeaderConfigurationKey = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
private let cellsFooterConfigurationKey = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)

private final class CellsConfigurationBox {
  var value: (any UIKit.UIContentConfiguration)?
  init(_ value: (any UIKit.UIContentConfiguration)?) { self.value = value }
}

// UITabBarControllerSidebar (iOS 18, absent on iOS 16): header and footer content shown above/below the tab list.
@available(iOS 18.0, macCatalyst 18.0, *)
extension UITabBarController.Sidebar {
  public var headerContentConfiguration: (any UIKit.UIContentConfiguration)? {
    get { (objc_getAssociatedObject(self, cellsHeaderConfigurationKey) as? CellsConfigurationBox)?.value }
    set {
      objc_setAssociatedObject(self, cellsHeaderConfigurationKey, CellsConfigurationBox(newValue), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }
  }

  public var footerContentConfiguration: (any UIKit.UIContentConfiguration)? {
    get { (objc_getAssociatedObject(self, cellsFooterConfigurationKey) as? CellsConfigurationBox)?.value }
    set {
      objc_setAssociatedObject(self, cellsFooterConfigurationKey, CellsConfigurationBox(newValue), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }
  }
}
