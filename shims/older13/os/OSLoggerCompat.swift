// os.Logger (iOS 14) on iOS 13.
// Module EncoreOS13, module-abi-name os.
import os.log

public struct Logger {
    private let object: OSLog

    @_silgen_name("$s2os6LoggerV9subsystem8categoryACSS_SStcfC")
    public init(subsystem: String, category: String) {
        self.object = OSLog(subsystem: subsystem, category: category)
    }

    public var logObject: OSLog {
        @_silgen_name("$s2os6LoggerV9logObjectSo03OS_a1_C0Cvg")
        get { object }
    }
}

// MARK: - OSSignposter (iOS 15)

public struct OSSignposter {
    public let logHandle: OSLog

    public init(subsystem: String, category: String) {
        self.logHandle = OSLog(subsystem: subsystem, category: category)
    }
}

public enum OSSignpostError: Error, Equatable {
    case none
    case doubleEnd
}

public final class OSSignpostIntervalState {
    public let signpostID: OSSignpostID
    public var isOpen: Bool

    public init(id: OSSignpostID, isOpen: Bool) {
        self.signpostID = id
        self.isOpen = isOpen
    }
}

public func checkForErrorAndConsumeState(state: OSSignpostIntervalState) -> OSSignpostError {
    if !state.isOpen {
        return .doubleEnd
    }
    state.isOpen = false
    return .none
}
