// OSAllocatedUnfairLock (iOS 16). Everything it does is compiled into the app; iOS 15 only lacks the type. Module os (module-abi-name). Its flags: missing/runtime/LockFlags.swift.
import Darwin

@frozen public struct OSAllocatedUnfairLock<State>: @unchecked Sendable {
    @usableFromInline let __lock: ManagedBuffer<State, os_unfair_lock>
}
