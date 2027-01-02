// Type-checking stand-in for the ActivityKit of iOS 16.0 and 16.1 (never linked). The SDK marks its own unavailable to Catalyst, which
// these modules are built for. Compiled with ABI name ActivityKit and library evolution, so calls bind to the system's exports.
import Foundation

public protocol ActivityAttributes: Decodable, Encodable {
    associatedtype ContentState: Decodable, Encodable, Hashable
}

public struct ActivityUIDismissalPolicy { var storage: AnyObject }
public struct AlertConfiguration {
    var storage: AnyObject
    public struct AlertSound: Sendable {
        public static var `default`: AlertSound { fatalError() }
    }
}
public struct PushType { var storage: AnyObject }

public final class ActivityAuthorizationInfo {
    init() { fatalError() }
}

public class Activity<Attributes: ActivityAttributes> {
    init() { fatalError() }
    public static func request(attributes: Attributes, contentState: Attributes.ContentState, pushType: PushType?) throws -> Activity<Attributes> { fatalError() }
    public var contentState: Attributes.ContentState { fatalError() }
    public var contentStateUpdates: ContentStateUpdates { fatalError() }
    public func update(using contentState: Attributes.ContentState) async { fatalError() }
    public func update(using contentState: Attributes.ContentState, alertConfiguration: AlertConfiguration?) async { fatalError() }
    public func end(using contentState: Attributes.ContentState?, dismissalPolicy: ActivityUIDismissalPolicy) async { fatalError() }

    public struct ContentStateUpdates {
        var storage: AnyObject
        public func makeAsyncIterator() -> Iterator { fatalError() }
        public struct Iterator {
            var storage: AnyObject
            public func next() async -> Attributes.ContentState? { fatalError() }
        }
    }
}
