// WidgetKit runtime surface used by TikTok 48.3.0 on iOS 13.1.
// Module EncoreWidgetKit13, module-abi-name WidgetKit.
import Foundation

public enum WidgetFamily: Int, Equatable {
    case systemSmall = 0
    case systemMedium = 1
    case systemLarge = 2
}

public struct WidgetInfo {
    public let kind: String
    public let family: WidgetFamily

    public init(kind: String, family: WidgetFamily) {
        self.kind = kind
        self.family = family
    }
}

open class WidgetCenter {
    public static let shared = WidgetCenter()

    public init() {}

    open func reloadTimelines(ofKind kind: String) {
        _ = kind
    }

    open func reloadAllTimelines() {}

    open func getCurrentConfigurations(_ completion: @escaping (Result<[WidgetInfo], Error>) -> Void) {
        completion(.success([]))
    }
}
