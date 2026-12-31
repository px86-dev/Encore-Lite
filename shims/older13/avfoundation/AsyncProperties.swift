// AVFoundation's iOS 16 async property keys and status API on iOS 13. Built as
// EncoreAVFoundation13 with module-abi-name AVFoundation. The keys read the
// synchronous AVFoundation properties that still exist on iOS 13.
import CoreGraphics
import CoreMedia
import Foundation
import AVFoundation

open class AVAnyAsyncProperty: CustomStringConvertible {
    public init() {}

    open var description: String {
        "AVAsyncProperty"
    }
}

open class AVPartialAsyncProperty<Root>: AVAnyAsyncProperty where Root: AVAsynchronousKeyValueLoading {}

open class AVAsyncProperty<Root, Value>: AVPartialAsyncProperty<Root> where Root: AVAsynchronousKeyValueLoading {
    let read: (Root) -> Value

    init(read: @escaping (Root) -> Value) {
        self.read = read
        super.init()
    }
}

extension AVAsyncProperty {
    public enum Status: CustomStringConvertible {
        case loading
        case loaded(Value)
        case failed(any Error)

        public var description: String {
            switch self {
            case .loading:
                return "loading"
            case .loaded(let value):
                return "loaded(\(String(describing: value)))"
            case .failed(let error):
                return "failed(\(String(describing: error)))"
            }
        }
    }
}

extension AVPartialAsyncProperty where Root: AVAsset {
    public static var duration: AVAsyncProperty<Root, CMTime> {
        AVAsyncProperty(read: { $0.duration })
    }
}

extension AVPartialAsyncProperty where Root: AVAssetTrack {
    public static var naturalSize: AVAsyncProperty<Root, CGSize> {
        AVAsyncProperty(read: { $0.naturalSize })
    }

    public static var preferredTransform: AVAsyncProperty<Root, CGAffineTransform> {
        AVAsyncProperty(read: { $0.preferredTransform })
    }
}

extension AVAsynchronousKeyValueLoading {
    public func status<T>(of property: AVAsyncProperty<Self, T>) -> AVAsyncProperty<Self, T>.Status {
        .loaded(property.read(self))
    }
}
