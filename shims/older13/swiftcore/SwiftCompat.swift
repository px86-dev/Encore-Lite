// Swift stdlib backports (Swift 5.3+) on iOS 13's libswiftCore.
// Module EncoreSwift13, module-abi-name Swift.
extension Double {
    @_silgen_name("$sSdySdSgSscfC")
    public init?(encoreSubstring substring: Substring) {
        guard let value = Double(String(substring)) else { return nil }
        self = value
    }
}

extension Float {
    @_silgen_name("$sSfySfSgSscfC")
    public init?(encoreSubstring substring: Substring) {
        guard let value = Float(String(substring)) else { return nil }
        self = value
    }
}

extension String {
    @_silgen_name("$sSS27unsafeUninitializedCapacity20initializingUTF8WithSSSi_SiSrys5UInt8VGKXEtKcfC")
    public static func _encoreInitUnsafeUninitializedCapacity(
        _ capacity: Int,
        initializingUTF8With initializer: (UnsafeMutableBufferPointer<UInt8>) throws -> Int
    ) rethrows -> String {
        let count = Swift.max(capacity, 0)
        let pointer = UnsafeMutablePointer<UInt8>.allocate(capacity: Swift.max(count, 1))
        defer { pointer.deallocate() }
        let buffer = UnsafeMutableBufferPointer(start: pointer, count: count)
        let written = try initializer(buffer)
        let clamped = Swift.max(0, Swift.min(written, count))
        return String(decoding: UnsafeBufferPointer(start: pointer, count: clamped), as: UTF8.self)
    }
}

@_silgen_name("$ss16_mangledTypeNameySSSgypXpF")
public func _encoreMangledTypeName(_ type: Any.Type) -> String? {
    // Fallback when iOS 13's libswiftCore lacks _mangledTypeName.
    nil
}

@frozen
public struct Float16 {
    public var _value: UInt16
    public init(_value: UInt16 = 0) {
        self._value = _value
    }
}
