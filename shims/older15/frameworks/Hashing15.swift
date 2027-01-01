// Hashing a time (iOS 16's Core Media), for iOS 15. That CMTime is Hashable is said in missing/borrowed/Borrowed.swift: the SDK's type is already, and
// the compiler leaves out a second conformance.
import CoreMedia

extension CMTime {
    public func hash(into hasher: inout Hasher) {
        guard isNumeric else { hasher.combine(flags.rawValue); return }
        // Equal times can have different scales.
        hasher.combine(seconds)
    }
    public var hashValue: Int { var hasher = Hasher(); hash(into: &hasher); return hasher.finalize() }
}
extension CMTimeRange {
    public func hash(into hasher: inout Hasher) { hasher.combine(start); hasher.combine(duration) }
    public var hashValue: Int { var hasher = Hasher(); hash(into: &hasher); return hasher.finalize() }
}
