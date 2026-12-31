// PencilKit Swift overlay shims used by TikTok 48.3.0 on iOS 13.1.
// Module EncorePencilKit13, module-abi-name PencilKit.
import CoreGraphics
import Foundation
import UIKit

public protocol PKTool {}

public struct PKInk {
    public var color: UIColor
    public var inkType: String

    public init(_ inkType: String, color: UIColor = .black) {
        self.inkType = inkType
        self.color = color
    }
}

public struct PKInkingTool: PKTool {
    public enum InkType: String {
        case pen
        case pencil
        case marker
    }

    public var inkType: InkType
    public var color: UIColor
    public var width: CGFloat

    public init(_ inkType: InkType, color: UIColor = .black, width: CGFloat? = nil) {
        self.inkType = inkType
        self.color = color
        self.width = width ?? 1.0
    }
}

public struct PKStrokePoint {
    public var location: CGPoint
    public var timeOffset: TimeInterval
    public var size: CGSize
    public var opacity: CGFloat
    public var force: CGFloat
    public var azimuth: CGFloat
    public var altitude: CGFloat

    public init(
        location: CGPoint,
        timeOffset: TimeInterval,
        size: CGSize,
        opacity: CGFloat,
        force: CGFloat,
        azimuth: CGFloat,
        altitude: CGFloat
    ) {
        self.location = location
        self.timeOffset = timeOffset
        self.size = size
        self.opacity = opacity
        self.force = force
        self.azimuth = azimuth
        self.altitude = altitude
    }
}

public struct PKStrokePath: Sequence {
    public var creationDate: Date
    private var points: [PKStrokePoint]

    public init() {
        self.creationDate = Date()
        self.points = []
    }

    public init<T: Sequence>(controlPoints: T, creationDate: Date) where T.Element == PKStrokePoint {
        self.points = Array(controlPoints)
        self.creationDate = creationDate
    }

    public func makeIterator() -> IndexingIterator<[PKStrokePoint]> {
        points.makeIterator()
    }
}

public struct PKStroke {
    public var ink: PKInk
    public var path: PKStrokePath
    public var transform: CGAffineTransform
    public var mask: UIBezierPath?

    public init(
        ink: PKInk,
        path: PKStrokePath,
        transform: CGAffineTransform = .identity,
        mask: UIBezierPath? = nil
    ) {
        self.ink = ink
        self.path = path
        self.transform = transform
        self.mask = mask
    }
}

public struct PKDrawing {
    public var strokes: [PKStroke]

    public init() {
        self.strokes = []
    }

    public init<S: Sequence>(strokes: S) where S.Element == PKStroke {
        self.strokes = Array(strokes)
    }

    public func image(from rect: CGRect, scale: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale > 0 ? scale : 1
        let size = CGSize(width: max(rect.width, 1), height: max(rect.height, 1))
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in }
    }

    @_silgen_name("$s9PencilKit9PKDrawingV19_bridgeToObjectiveCSoABCyF")
    public func _bridgeToObjectiveC() -> AnyObject {
        if let cls = NSClassFromString("PKDrawing") as? NSObject.Type {
            return cls.init()
        }
        return NSObject()
    }

    @_silgen_name("$s9PencilKit9PKDrawingV36_unconditionallyBridgeFromObjectiveCyACSoABCSgFZ")
    public static func _unconditionallyBridgeFromObjectiveC(_ source: AnyObject?) -> PKDrawing {
        _ = source
        return PKDrawing()
    }
}

extension UIView {
    @_silgen_name("$sSo12PKCanvasViewC9PencilKitE4toolAC6PKTool_pvs")
    public func _encoreSetPKCanvasTool(_ newValue: any PKTool) {
        _ = newValue
    }
}
