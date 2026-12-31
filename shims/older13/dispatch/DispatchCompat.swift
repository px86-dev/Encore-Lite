// DispatchWorkItem.init(flags:block:) (newer Swift Dispatch overlay) on iOS 13.
// Module EncoreDispatch13, module-abi-name Dispatch.
import Dispatch

extension DispatchWorkItem {
    // Allocating entry point (called directly and through the dispatch thunk).
    @_silgen_name("$s8Dispatch0A8WorkItemC5flags5blockAcA0abC5FlagsV_yyXBtcfC")
    public static func _encoreDirectAllocatingInit(
        flags: __owned DispatchWorkItemFlags,
        block: __owned @escaping @convention(block) () -> Void
    ) -> DispatchWorkItem {
        DispatchWorkItem(qos: .unspecified, flags: flags, block: block)
    }

    // Allocating entry point (called through the dispatch thunk).
    @_silgen_name("$s8Dispatch0A8WorkItemC5flags5blockAcA0abC5FlagsV_yyXBtcfCTj")
    public static func _encoreAllocatingInit(
        flags: __owned DispatchWorkItemFlags,
        block: __owned @escaping @convention(block) () -> Void
    ) -> DispatchWorkItem {
        DispatchWorkItem(qos: .unspecified, flags: flags, block: block)
    }

    // Non-allocating initializer entry point. The caller's self is left untouched (and leaks) rather than
    // destroying an instance that may still be uninitialized.
    @_silgen_name("$s8Dispatch0A8WorkItemC5flags5blockAcA0abC5FlagsV_yyXBtcfc")
    public func _encoreNonAllocatingInit(
        flags: __owned DispatchWorkItemFlags,
        block: __owned @escaping @convention(block) () -> Void
    ) -> DispatchWorkItem {
        DispatchWorkItem(qos: .unspecified, flags: flags, block: block)
    }
}
