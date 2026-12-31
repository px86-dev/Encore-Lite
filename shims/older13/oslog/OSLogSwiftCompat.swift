// OSLog Swift overlay method missing on iOS 13.1.
// Module EncoreOSLog13, module-abi-name OSLog.
// Uses extension NSObject so `self` uses Swift's instance-method convention (x20).
import Foundation

extension NSObject {
    @_silgen_name("$sSo10OSLogStoreC0A0E10getEntries4with2at8matchings11AnySequenceVySo0A5EntryCGSo0A17EnumeratorOptionsV_So0A8PositionCSgSo11NSPredicateCSgtKF")
    public func _encoreOSLogStoreGetEntries(
        with options: UInt,
        at position: AnyObject?,
        matching predicate: NSPredicate?
    ) throws -> AnySequence<AnyObject> {
        _ = options
        _ = position
        _ = predicate
        return AnySequence([])
    }
}
