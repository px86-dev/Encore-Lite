// Real Swift types whose compiler-generated metadata and value witness tables
// back placeholder *Ma accessors for unavailable iOS 14-26 framework types
// touched eagerly during iOS 13.1 Swift 5.1 __swift5_proto conformance scans.
public struct _EncorePlaceholderValue {
    public var storage: Int = 0
}

public enum _EncorePlaceholderEnum {
    case unavailable
}

public final class _EncorePlaceholderObject {}

@_cdecl("encore13_placeholder_value_meta")
public func encore13_placeholder_value_meta() -> UnsafeRawPointer {
    unsafeBitCast(_EncorePlaceholderValue.self, to: UnsafeRawPointer.self)
}

@_cdecl("encore13_placeholder_enum_meta")
public func encore13_placeholder_enum_meta() -> UnsafeRawPointer {
    unsafeBitCast(_EncorePlaceholderEnum.self, to: UnsafeRawPointer.self)
}

@_cdecl("encore13_placeholder_object_meta")
public func encore13_placeholder_object_meta() -> UnsafeRawPointer {
    unsafeBitCast(_EncorePlaceholderObject.self, to: UnsafeRawPointer.self)
}
