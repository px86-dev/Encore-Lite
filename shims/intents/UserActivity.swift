// Preserve values on the activity for other in-process readers. Never serialize
// the identifier into userInfo or advertise an entitlement to system services.
import AppIntents
import Foundation

import ObjectiveC
private var entityKey17: UInt8 = 0
private final class EntityReference17 {
    let value: EntityIdentifier
    init(_ value: EntityIdentifier) { self.value = value }
}
extension NSUserActivity {
    @_silgen_name("$sSo14NSUserActivityC10AppIntentsE19appEntityIdentifierAC0fG0VSgvs")
    public func encoreSetEntityIdentifier(_ identifier: __owned EntityIdentifier?) {
        objc_setAssociatedObject(self, &entityKey17, identifier.map(EntityReference17.init), .OBJC_ASSOCIATION_RETAIN)
    }
    @_silgen_name("$sSo14NSUserActivityC10AppIntentsE19appEntityIdentifierAC0fG0VSgvg")
    public func encoreEntityIdentifier() -> EntityIdentifier? {
        (objc_getAssociatedObject(self, &entityKey17) as? EntityReference17)?.value
    }
}
