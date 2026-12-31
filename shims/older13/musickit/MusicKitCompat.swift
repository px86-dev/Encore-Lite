// MusicKit (iOS 15) stub surface used by TikTok 48.3.0 on iOS 13.1.
// Module EncoreMusicKit13, module-abi-name MusicKit.
import Combine
import Foundation

public struct MusicItemID: Equatable, Hashable, RawRepresentable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.rawValue = value
    }
}

public protocol MusicItem {
    var id: MusicItemID { get }
}

public protocol PlayableMusicItem: MusicItem {}

public protocol FilterableMusicItem: MusicItem {
    associatedtype FilterType
}

public protocol SongFilter {
    var id: MusicItemID { get }
}

public struct Artwork: Equatable, Hashable, Decodable {
    public let rawURL: String?

    public init(rawURL: String? = nil) {
        self.rawURL = rawURL
    }

    public func url(width: Int, height: Int) -> URL? {
        _ = width
        _ = height
        guard let rawURL = rawURL else { return nil }
        return URL(string: rawURL)
    }
}

public struct Song: MusicItem, PlayableMusicItem, FilterableMusicItem, Equatable, Decodable {
    public typealias FilterType = SongFilter

    public let id: MusicItemID
    public let title: String
    public let artistName: String
    public let artwork: Artwork?
    public let duration: TimeInterval?

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case artistName
        case artwork
        case duration
    }

    public init(
        id: MusicItemID,
        title: String = "",
        artistName: String = "",
        artwork: Artwork? = nil,
        duration: TimeInterval? = nil
    ) {
        self.id = id
        self.title = title
        self.artistName = artistName
        self.artwork = artwork
        self.duration = duration
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawID = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
        self.id = MusicItemID(rawID)
        self.title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.artistName = try container.decodeIfPresent(String.self, forKey: .artistName) ?? ""
        self.artwork = try container.decodeIfPresent(Artwork.self, forKey: .artwork)
        self.duration = try container.decodeIfPresent(TimeInterval.self, forKey: .duration)
    }
}

public struct MusicItemCollection<MusicItemType: MusicItem>: RandomAccessCollection {
    public typealias Element = MusicItemType
    public typealias Index = Int
    public typealias Iterator = IndexingIterator<MusicItemCollection<MusicItemType>>

    private var storage: [MusicItemType]

    public init(_ items: [MusicItemType] = []) {
        self.storage = items
    }

    public var startIndex: Int { storage.startIndex }
    public var endIndex: Int { storage.endIndex }

    public func index(after i: Int) -> Int { storage.index(after: i) }
    public func index(before i: Int) -> Int { storage.index(before: i) }

    public subscript(position: Int) -> MusicItemType {
        storage[position]
    }
}

public struct MusicDataRequest {
    public struct Error: Swift.Error {
        public let status: Int
        public let code: Int
        public let title: String
        public let detailText: String

        public init(status: Int = 501, code: Int = 501, title: String = "Unavailable", detailText: String = "MusicKit is unavailable on iOS 13.") {
            self.status = status
            self.code = code
            self.title = title
            self.detailText = detailText
        }
    }
}

public struct MusicCatalogResourceResponse<MusicItemType: MusicItem> {
    public let items: MusicItemCollection<MusicItemType>

    public init(items: MusicItemCollection<MusicItemType> = MusicItemCollection()) {
        self.items = items
    }
}

public struct MusicCatalogResourceRequest<MusicItemType: MusicItem & Decodable> {
    public init<Value>(matching keyPath: KeyPath<MusicItemType.FilterType, Value>, equalTo value: Value) where MusicItemType: FilterableMusicItem {
        _ = keyPath
        _ = value
    }

    public init<Value>(matching keyPath: KeyPath<MusicItemType.FilterType, Value>, memberOf values: [Value]) where MusicItemType: FilterableMusicItem {
        _ = keyPath
        _ = values
    }

    public func response() async throws -> MusicCatalogResourceResponse<MusicItemType> {
        throw MusicDataRequest.Error()
    }
}

open class MusicPlayer {
    public enum RepeatMode {
        case none
        case one
        case all
    }

    public enum PlaybackStatus: Equatable {
        case stopped
        case playing
        case paused
        case interrupted
        case seekingForward
        case seekingBackward
    }

    open class State {
        private let subject = PassthroughSubject<Void, Never>()
        open var objectWillChange: AnyPublisher<Void, Never> {
            subject.eraseToAnyPublisher()
        }
        open var playbackStatus: PlaybackStatus = .stopped
        open var repeatMode: RepeatMode? = MusicPlayer.RepeatMode.none

        public init() {}
    }

    open class Queue {
        public struct Entry: Equatable {
            public enum Item: Equatable {
                case song(Song)

                public var id: MusicItemID {
                    switch self {
                    case .song(let song):
                        return song.id
                    }
                }
            }

            public let id: String
            public let item: Item?
            public let startTime: TimeInterval?
            public let endTime: TimeInterval?

            public init(_ playableMusicItem: any PlayableMusicItem, startTime: TimeInterval? = nil, endTime: TimeInterval? = nil) {
                if let song = playableMusicItem as? Song {
                    self.id = song.id.rawValue
                    self.item = .song(song)
                } else {
                    self.id = playableMusicItem.id.rawValue
                    self.item = nil
                }
                self.startTime = startTime
                self.endTime = endTime
            }

            public static func == (lhs: Entry, rhs: Entry) -> Bool {
                lhs.id == rhs.id && lhs.item == rhs.item
            }
        }

        private let subject = PassthroughSubject<Void, Never>()
        open var objectWillChange: AnyPublisher<Void, Never> {
            subject.eraseToAnyPublisher()
        }
        open var currentEntry: Entry?

        public init() {
            self.currentEntry = nil
        }

        public required init<S: Sequence, P: PlayableMusicItem>(for playableItems: S, startingAt startPlayableItem: P? = nil) where P == S.Element {
            let items = Array(playableItems)
            if let start = startPlayableItem {
                self.currentEntry = Entry(start)
            } else if let first = items.first {
                self.currentEntry = Entry(first)
            } else {
                self.currentEntry = nil
            }
        }
    }

    public let state: State = State()
    open var isPreparedToPlay: Bool = false
    open var playbackTime: TimeInterval = 0

    public init() {}

    open func prepareToPlay() async throws {}
    open func play() async throws {}
    open func pause() {}
    open func stop() {}
    open func skipToNextEntry() async throws {}
    open func skipToPreviousEntry() async throws {}
}

open class ApplicationMusicPlayer: MusicPlayer {
    open class Queue: MusicPlayer.Queue {
        public struct Entries: ExpressibleByArrayLiteral, RangeReplaceableCollection, MutableCollection, RandomAccessCollection {
            public typealias Element = MusicPlayer.Queue.Entry
            public typealias Index = Int
            public typealias Iterator = IndexingIterator<Entries>

            private var storage: [MusicPlayer.Queue.Entry]

            public init() {
                self.storage = []
            }

            public init(arrayLiteral elements: MusicPlayer.Queue.Entry...) {
                self.storage = elements
            }

            public var startIndex: Int { storage.startIndex }
            public var endIndex: Int { storage.endIndex }

            public func index(after i: Int) -> Int { storage.index(after: i) }
            public func index(before i: Int) -> Int { storage.index(before: i) }

            public subscript(position: Int) -> MusicPlayer.Queue.Entry {
                get { storage[position] }
                set { storage[position] = newValue }
            }

            public mutating func replaceSubrange<C: Collection>(_ subrange: Range<Int>, with newElements: C) where C.Element == MusicPlayer.Queue.Entry {
                storage.replaceSubrange(subrange, with: newElements)
            }
        }

        open var entries: Entries = Entries()

        public override init() {
            super.init()
        }

        public required init<S: Sequence, P: PlayableMusicItem>(for playableItems: S, startingAt startPlayableItem: P? = nil) where P == S.Element {
            let list = Array(playableItems)
            super.init(for: list, startingAt: startPlayableItem)
            self.entries = Entries()
            self.entries.append(contentsOf: list.map { MusicPlayer.Queue.Entry($0) })
        }
    }

    public static let shared = ApplicationMusicPlayer()
    open var queue: ApplicationMusicPlayer.Queue = ApplicationMusicPlayer.Queue()

    public override init() {
        super.init()
    }
}

open class SystemMusicPlayer: MusicPlayer {
    public static let shared = SystemMusicPlayer()
    open var queue: MusicPlayer.Queue = MusicPlayer.Queue()

    public override init() {
        super.init()
    }
}
