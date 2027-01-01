// Types and members of newer Swift concurrency libraries that iOS 16's lacks. Compiled under the ABI name Swift, which is what
// _Concurrency's own declarations are mangled with. (withDiscardingTaskGroup and cancelAll: ../../mobile/TaskGroups.swift.)
import Builtin
import _Concurrency

@_silgen_name("swift_taskGroup_isEmpty") private func groupIsEmpty(_ group: Builtin.RawPointer) -> Bool
@_silgen_name("swift_taskGroup_isCancelled") private func groupIsCancelled(_ group: Builtin.RawPointer) -> Bool

/// Holds an ordinary group: finished tasks are let go of when it drains.
@frozen public struct DiscardingTaskGroup {
    public let _group: Builtin.RawPointer
    public init(group: Builtin.RawPointer) { _group = group }
    public var isEmpty: Bool { groupIsEmpty(_group) }
    public var isCancelled: Bool { groupIsCancelled(_group) }
}
@frozen public struct ThrowingDiscardingTaskGroup<Failure: Error> {
    public let _group: Builtin.RawPointer
    public init(group: Builtin.RawPointer) { _group = group }
    public var isEmpty: Bool { groupIsEmpty(_group) }
    public var isCancelled: Bool { groupIsCancelled(_group) }
    /// The first error cancels the rest; the caller throws the body's own error itself.
    public mutating func awaitAllRemainingTasks(bodyError: Error?) async throws {
        var group = unsafeBitCast(_group, to: ThrowingTaskGroup<Void, any Error>.self), first: (any Error)?
        if bodyError != nil { group.cancelAll() }
        while true {
            do { if try await group.next() == nil { break } } catch {
                if first == nil { first = error; group.cancelAll() }
            }
        }
        if bodyError == nil, let first { throw first }
    }
}

@frozen public struct JobPriority: Sendable {
    public typealias RawValue = UInt8
    public var rawValue: UInt8
    init(byte: UInt8) { rawValue = byte }
}
extension EncoreConcurrencyMore::JobPriority: Equatable { public static func == (lhs: Self, rhs: Self) -> Bool { lhs.rawValue == rhs.rawValue } }
extension EncoreConcurrencyMore::JobPriority: Comparable { public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue } }

extension UnownedJob {
    @_silgen_name("$sScJ8prioritys11JobPriorityVvg") public func encorePriority() -> EncoreConcurrencyMore::JobPriority { .init(byte: encoreExecutorJobPriority(unsafeBitCast(self, to: UnsafeRawPointer.self))) }
    @_silgen_name("$sScJ11descriptionSSvg") public func encoreDescription() -> String { "UnownedJob(\(unsafeBitCast(self, to: UInt.self)))" }
}
extension TaskPriority {
    @_silgen_name("$sScPyScPSgs11JobPriorityVcfC") public static func encoreOf(_ priority: EncoreConcurrencyMore::JobPriority) -> TaskPriority? { priority.rawValue == 0 ? nil : TaskPriority(rawValue: priority.rawValue) }
    func encoreDescription() -> String {
        switch rawValue { case 25: return "TaskPriority.high"; case 21: return "TaskPriority.medium"; case 17: return "TaskPriority.low"; case 9: return "TaskPriority.background"; default: return "TaskPriority(rawValue: \(rawValue))" }
    }
}
extension TaskPriority: CustomStringConvertible { public var description: String { encoreDescription() } }
extension GlobalActor {
    @_silgen_name("$ss11GlobalActorPsE20preconditionIsolated_4file4lineySSyXK_s12StaticStringVSutFZ")
    public static func encorePrecondition(_ message: @autoclosure () -> String, file: StaticString, line: UInt) {}
}
extension UnsafeCurrentTask {
    @_silgen_name("$sSct12basePriorityScPvg") public func encoreBasePriority() -> TaskPriority { priority }
}
extension UnownedSerialExecutor {
    @_silgen_name("$sSce15complexEqualityScexh_tcScfRzlufC") public static func encoreComplex<E: SerialExecutor>(_ executor: __shared E) -> UnownedSerialExecutor { UnownedSerialExecutor(ordinary: executor) }
}

// The executor by itself, as a function that apps for iOS 18 find in the library (LINE, Yubo).
extension SerialExecutor {
    @_silgen_name("$sScfsE23asUnownedSerialExecutorSceyF") public func encoreUnowned() -> UnownedSerialExecutor { UnownedSerialExecutor(ordinary: self) }
}
