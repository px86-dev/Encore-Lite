// View.handlesGameControllerEvents (iOS 18, its options iOS 26): from iOS 18 on a view says with it that it wants the
// events of a game controller itself, and not turned into taps. Older versions never turn them into anything: GCController
// always reports them, so the view is only passed on.
import GameController
import SwiftUI

public struct GameControllerEventHandlingOptions {
    var receivesEvents = false
    public init() {}
    public static func receivesEventsInView(_ receivesEventsInView: Bool) -> GameControllerEventHandlingOptions {
        var options = GameControllerEventHandlingOptions(); options.receivesEvents = receivesEventsInView; return options
    }
}

extension View {
    nonisolated public func handlesGameControllerEvents(matching types: GCUIEventTypes) -> some View { self }
    nonisolated public func handlesGameControllerEvents(matching types: GCUIEventTypes, withOptions options: GameControllerEventHandlingOptions?) -> some View { self }
}
