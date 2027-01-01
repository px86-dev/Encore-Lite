// How OSAllocatedUnfairLock waits (iOS 18). What locks with it is compiled into the app, which asks for the type and this one flag (Netflix). Module os.
import Darwin

public struct OSAllocatedUnfairLockFlags: OptionSet, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let adaptiveSpin = OSAllocatedUnfairLockFlags(rawValue: 0x40000)      // OS_UNFAIR_LOCK_FLAG_ADAPTIVE_SPIN
    @usableFromInline var _translatedValue: __os_unfair_lock_flags_t { .init(rawValue: rawValue) }
}
