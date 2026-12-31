// URL path-component helpers taking UTType, for iOS 13.
// Module EncoreTypes13, module-abi-name UniformTypeIdentifiers.
import Foundation

extension URL {
    public func appendingPathComponent(_ component: String, conformingTo type: UTType) -> URL {
        let extensionName = type.preferredFilenameExtension
        if !component.isEmpty, component != ".", component != "..",
           (component as NSString).pathExtension.isEmpty,
           let extensionName = extensionName, !extensionName.isEmpty {
            return appendingPathComponent("\(component).\(extensionName)")
        }
        return appendingPathComponent(component)
    }
}
