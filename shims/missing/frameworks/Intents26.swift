// Where an intent may run, which older systems do not ask: they go by openAppWhenRun. Module AppIntents (module-abi-name).
import AppIntents

public struct IntentModes: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public struct ForegroundMode: Hashable, Sendable {
        let number: Int
        public static var immediate: Self { Self(number: 2) }
        public static var deferred: Self { Self(number: 4) }
        public static var dynamic: Self { Self(number: 8) }
    }
    public static var background: Self { Self(rawValue: 1) }
    public static var foreground: Self { foreground(.immediate) }
    public static func foreground(_ mode: EncoreIntents26::IntentModes.ForegroundMode) -> Self { Self(rawValue: mode.number) }
}
extension AppIntent {
    public static var supportedModes: EncoreIntents26::IntentModes { .background }
}
// Where an intent runs now. On older systems an extension's intents run in the extension, and those of the app where the system started it.
extension IntentModes {
    public struct Current: Hashable, Sendable, CustomDebugStringConvertible {
        let inForeground: Bool
        public static var background: Self { Self(inForeground: false) }
        public static var foreground: Self { Self(inForeground: true) }
        public var canContinueInForeground: Bool { inForeground }
        public var debugDescription: String { inForeground ? "foreground" : "background" }
    }
}
extension IntentSystemContext {
    public var currentMode: EncoreIntents26::IntentModes.Current { .background }
}
extension AppIntent {
    // The app cannot be brought to the front from here: "run it again" is what the older error asks for.
    public func needsToContinueInForegroundError(_ dialog: IntentDialog? = nil, alwaysConfirm: Bool = true) -> AppIntentError { .restartPerform }
}
