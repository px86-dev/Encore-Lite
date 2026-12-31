// GroupActivities (SharePlay, iOS 15) stub surface used by TikTok 48.3.0 on iOS 13.1.
// Module EncoreGroupActivities13, module-abi-name GroupActivities.
import Combine
import CoreGraphics
import Foundation

public struct GroupActivityMetadata: Codable {
    public struct ActivityType: Hashable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public static let watchTogether = ActivityType(rawValue: "watchTogether")
        public static let generic = ActivityType(rawValue: "generic")
        public static let listenTogether = ActivityType(rawValue: "listenTogether")
    }

    public var title: String?
    public var previewImage: CGImage?
    public var type: ActivityType

    public init() {
        self.title = nil
        self.previewImage = nil
        self.type = .generic
    }

    private enum CodingKeys: String, CodingKey {
        case title
        case type
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.title = try container.decodeIfPresent(String.self, forKey: .title)
        let rawType = try container.decodeIfPresent(String.self, forKey: .type) ?? "generic"
        self.type = ActivityType(rawValue: rawType)
        self.previewImage = nil
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encode(type.rawValue, forKey: .type)
    }
}

public enum GroupActivityActivationResult {
    case activationPreferred
    case activationDisabled
    case cancelled
}

public protocol GroupActivity: Codable {
    static var activityIdentifier: String { get }
    var metadata: GroupActivityMetadata { get }
    static func _identifiable(by id: String) -> Bool
}

extension GroupActivity {
    public static var activityIdentifier: String {
        String(reflecting: Self.self)
    }

    public static func _identifiable(by id: String) -> Bool {
        id == activityIdentifier
    }

    public func prepareForActivation() async -> GroupActivityActivationResult {
        .activationDisabled
    }

    public func activate() async throws -> Bool {
        false
    }

    public static func sessions() -> GroupSession<Self>.Sessions {
        GroupSession<Self>.Sessions()
    }
}

public struct Participant: Hashable {
    public let id: UUID

    public init(id: UUID = UUID()) {
        self.id = id
    }
}

public enum Participants {
    case all
    case only(Set<Participant>)
}

public final class GroupStateObserver: ObservableObject {
    @Published public var isEligibleForGroupSession: Bool = false

    public init() {}
}

public final class GroupSession<ActivityType: GroupActivity>: ObservableObject {
    public enum State {
        case waiting
        case joined
        case invalidated(reason: Error)
    }

    public struct Sessions: AsyncSequence {
        public typealias Element = GroupSession<ActivityType>

        public struct Iterator: AsyncIteratorProtocol {
            public mutating func next() async -> GroupSession<ActivityType>? {
                nil
            }
            @available(iOS 18.0, *)
            public mutating func next(isolation actor: isolated (any Actor)?) async -> GroupSession<ActivityType>? {
                nil
            }
        }

        public init() {}

        public func makeAsyncIterator() -> Iterator {
            Iterator()
        }
    }

    public let id: UUID = UUID()
    @Published public var state: State = .waiting
    @Published public var activity: ActivityType
    @Published public var activeParticipants: Set<Participant> = []
    public let localParticipant: Participant = Participant()

    public init(activity: ActivityType) {
        self.activity = activity
    }

    public func join() {}
    public func leave() {}
    public func end() {}
}

public final class GroupSessionMessenger {
    public struct MessageContext {
        public var source: Participant

        public init(source: Participant) {
            self.source = source
        }
    }

    public struct Messages<Message: Codable>: AsyncSequence {
        public typealias Element = (Message, MessageContext)

        public struct Iterator: AsyncIteratorProtocol {
            public mutating func next() async -> (Message, MessageContext)? {
                nil
            }
            @available(iOS 18.0, *)
            public mutating func next(isolation actor: isolated (any Actor)?) async -> (Message, MessageContext)? {
                nil
            }
        }

        public init() {}

        public func makeAsyncIterator() -> Iterator {
            Iterator()
        }
    }

    public init<Activity: GroupActivity>(session: GroupSession<Activity>) {
        _ = session
    }

    public func send<Message: Codable>(_ message: Message, to participants: Participants = .all) async throws {
        _ = message
        _ = participants
    }

    public func messages<Message: Codable>(of type: Message.Type) -> Messages<Message> {
        _ = type
        return Messages<Message>()
    }
}

extension NSObject {
    @_silgen_name("$sSo21AVPlaybackCoordinatorC15GroupActivitiesE21coordinateWithSessionyyAC0cG0CyxGAC0C8ActivityRzlF")
    public func _encoreCoordinateWithSession<T: GroupActivity>(_ session: GroupSession<T>) {
        _ = session
    }
}
