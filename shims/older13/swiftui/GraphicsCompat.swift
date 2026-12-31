import CoreFoundation
import CoreGraphics
import Foundation
import SwiftUI
import UIKit

@_silgen_name("CGContextSaveGState") private func encoreCGContextSaveGState(_ context: CGContext)
@_silgen_name("CGContextRestoreGState") private func encoreCGContextRestoreGState(_ context: CGContext)
@_silgen_name("CGContextSetAlpha") private func encoreCGContextSetAlpha(_ context: CGContext, _ alpha: CGFloat)
@_silgen_name("CGContextSetShouldAntialias") private func encoreCGContextSetShouldAntialias(_ context: CGContext, _ enabled: Bool)
@_silgen_name("CGContextSetFillColorWithColor") private func encoreCGContextSetFillColorWithColor(_ context: CGContext, _ color: CGColor)
@_silgen_name("CGContextAddPath") private func encoreCGContextAddPath(_ context: CGContext, _ path: CGPath)
@_silgen_name("CGContextFillPath") private func encoreCGContextFillPath(_ context: CGContext)
@_silgen_name("CGContextEOFillPath") private func encoreCGContextEOFillPath(_ context: CGContext)
@_silgen_name("CGContextClip") private func encoreCGContextClip(_ context: CGContext)
@_silgen_name("CGContextEOClip") private func encoreCGContextEOClip(_ context: CGContext)
@_silgen_name("CGColorSpaceCreateDeviceRGB") private func encoreCGColorSpaceCreateDeviceRGB() -> CGColorSpace
@_silgen_name("CGGradientCreateWithColors") private func encoreCGGradientCreateWithColors(_ space: CGColorSpace?, _ colors: CFArray, _ locations: UnsafePointer<CGFloat>?) -> CGGradient?

// MARK: - GraphicsContext

public struct GraphicsContext {
    public struct BlendMode: RawRepresentable, Equatable {
        public let rawValue: Int32

        public init(rawValue: Int32) {
            self.rawValue = rawValue
        }

        public static var normal: BlendMode { BlendMode(rawValue: CGBlendMode.normal.rawValue) }
        public static var multiply: BlendMode { BlendMode(rawValue: CGBlendMode.multiply.rawValue) }
        public static var screen: BlendMode { BlendMode(rawValue: CGBlendMode.screen.rawValue) }
        public static var overlay: BlendMode { BlendMode(rawValue: CGBlendMode.overlay.rawValue) }
        public static var darken: BlendMode { BlendMode(rawValue: CGBlendMode.darken.rawValue) }
        public static var lighten: BlendMode { BlendMode(rawValue: CGBlendMode.lighten.rawValue) }
        public static var colorDodge: BlendMode { BlendMode(rawValue: CGBlendMode.colorDodge.rawValue) }
        public static var colorBurn: BlendMode { BlendMode(rawValue: CGBlendMode.colorBurn.rawValue) }
        public static var softLight: BlendMode { BlendMode(rawValue: CGBlendMode.softLight.rawValue) }
        public static var hardLight: BlendMode { BlendMode(rawValue: CGBlendMode.hardLight.rawValue) }
        public static var difference: BlendMode { BlendMode(rawValue: CGBlendMode.difference.rawValue) }
        public static var exclusion: BlendMode { BlendMode(rawValue: CGBlendMode.exclusion.rawValue) }
        public static var hue: BlendMode { BlendMode(rawValue: CGBlendMode.hue.rawValue) }
        public static var saturation: BlendMode { BlendMode(rawValue: CGBlendMode.saturation.rawValue) }
        public static var color: BlendMode { BlendMode(rawValue: CGBlendMode.color.rawValue) }
        public static var luminosity: BlendMode { BlendMode(rawValue: CGBlendMode.luminosity.rawValue) }
        public static var clear: BlendMode { BlendMode(rawValue: CGBlendMode.clear.rawValue) }
        public static var copy: BlendMode { BlendMode(rawValue: CGBlendMode.copy.rawValue) }
        public static var sourceIn: BlendMode { BlendMode(rawValue: CGBlendMode.sourceIn.rawValue) }
        public static var sourceOut: BlendMode { BlendMode(rawValue: CGBlendMode.sourceOut.rawValue) }
        public static var sourceAtop: BlendMode { BlendMode(rawValue: CGBlendMode.sourceAtop.rawValue) }
        public static var destinationOver: BlendMode { BlendMode(rawValue: CGBlendMode.destinationOver.rawValue) }
        public static var destinationIn: BlendMode { BlendMode(rawValue: CGBlendMode.destinationIn.rawValue) }
        public static var destinationOut: BlendMode { BlendMode(rawValue: CGBlendMode.destinationOut.rawValue) }
        public static var destinationAtop: BlendMode { BlendMode(rawValue: CGBlendMode.destinationAtop.rawValue) }
        public static var xor: BlendMode { BlendMode(rawValue: CGBlendMode.xor.rawValue) }
        public static var plusDarker: BlendMode { BlendMode(rawValue: CGBlendMode.plusDarker.rawValue) }
        public static var plusLighter: BlendMode { BlendMode(rawValue: CGBlendMode.plusLighter.rawValue) }
    }

    public struct ClipOptions: OptionSet {
        public let rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        public static var inverse: ClipOptions { ClipOptions(rawValue: 1 << 0) }
    }

    public struct GradientOptions: OptionSet {
        public let rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        public static var `repeat`: GradientOptions { GradientOptions(rawValue: 1 << 0) }
        public static var mirror: GradientOptions { GradientOptions(rawValue: 1 << 1) }
        public static var linearColor: GradientOptions { GradientOptions(rawValue: 1 << 2) }
    }

    public struct Shading {
        fileprivate enum Kind {
            case empty
            case color(Color)
            case linear(Gradient, CGPoint, CGPoint, GradientOptions)
            case radial(Gradient, CGPoint, CGFloat, CGFloat, GradientOptions)
        }

        fileprivate let kind: Kind

        fileprivate init(kind: Kind) {
            self.kind = kind
        }

        public static func color(_ color: Color) -> Shading {
            Shading(kind: .color(color))
        }

        public static func linearGradient(_ gradient: Gradient,
                                          startPoint: CGPoint,
                                          endPoint: CGPoint,
                                          options: GradientOptions = GradientOptions()) -> Shading {
            Shading(kind: .linear(gradient, startPoint, endPoint, options))
        }

        public static func radialGradient(_ gradient: Gradient,
                                          center: CGPoint,
                                          startRadius: CGFloat,
                                          endRadius: CGFloat,
                                          options: GradientOptions = GradientOptions()) -> Shading {
            Shading(kind: .radial(gradient, center, startRadius, endRadius, options))
        }
    }

    public struct ResolvedText {
        public var shading: Shading
        fileprivate let text: Text?

        fileprivate init(text: Text?, shading: Shading) {
            self.text = text
            self.shading = shading
        }

        public func measure(in size: CGSize) -> CGSize {
            // iOS 13 has no public Text measurement API.
            return .zero
        }
    }

    public struct ResolvedImage {
        public let size: CGSize
        public let baseline: CGFloat
        public var shading: Shading?

        fileprivate init(size: CGSize = .zero, baseline: CGFloat = 0, shading: Shading? = nil) {
            self.size = size
            self.baseline = baseline
            self.shading = shading
        }
    }

    fileprivate final class Storage {
        let cgContext: CGContext?
        var transform: CGAffineTransform = .identity
        var opacity: Double = 1
        var blendMode: BlendMode = .normal
        var size: CGSize = .zero

        init(cgContext: CGContext?) {
            self.cgContext = cgContext
        }
    }

    fileprivate let storage: Storage

    fileprivate init(cgContext: CGContext?, size: CGSize = .zero) {
        let storage = Storage(cgContext: cgContext)
        storage.size = size
        self.storage = storage
    }

    public var opacity: Double {
        get { storage.opacity }
        set { storage.opacity = newValue }
    }

    public var blendMode: BlendMode {
        get { storage.blendMode }
        set { storage.blendMode = newValue }
    }

    public var transform: CGAffineTransform {
        get { storage.transform }
        set { storage.transform = newValue }
    }

    public var clipBoundingRect: CGRect {
        // The fallback renderer does not track arbitrary clip bounds.
        return .zero
    }

    public mutating func scaleBy(x: CGFloat, y: CGFloat) {
        storage.cgContext?.scaleBy(x: x, y: y)
    }

    public mutating func translateBy(x: CGFloat, y: CGFloat) {
        storage.cgContext?.translateBy(x: x, y: y)
    }

    public mutating func rotate(by angle: Angle) {
        storage.cgContext?.rotate(by: CGFloat(angle.radians))
    }

    public mutating func concatenate(_ matrix: CGAffineTransform) {
        storage.transform = matrix
        storage.cgContext?.concatenate(matrix)
    }

    public mutating func clip(to path: Path, style: FillStyle = FillStyle(), options: ClipOptions = ClipOptions()) {
        guard let context = storage.cgContext else { return }
        if options.contains(.inverse) {
            context.addRect(CGRect(x: -1_000_000, y: -1_000_000, width: 2_000_000, height: 2_000_000))
            encoreCGContextAddPath(context, path.cgPath)
            encoreCGContextEOClip(context)
        } else {
            encoreCGContextAddPath(context, path.cgPath)
            if style.isEOFilled {
                encoreCGContextEOClip(context)
            } else {
                encoreCGContextClip(context)
            }
        }
    }

    public mutating func clipToLayer(opacity: Double = 1,
                                     options: ClipOptions = ClipOptions(),
                                     content: (inout GraphicsContext) throws -> Void) rethrows {
        try drawLayer(content: content)
    }

    public func resolve(_ text: Text) -> ResolvedText {
        ResolvedText(text: text, shading: Shading.color(.black))
    }

    public func resolve(_ image: Image) -> ResolvedImage {
        ResolvedImage()
    }

    public func resolve(_ shading: Shading) -> Shading {
        shading
    }

    public func drawLayer(content: (inout GraphicsContext) throws -> Void) rethrows {
        guard let context = storage.cgContext else {
            var child = GraphicsContext(cgContext: nil, size: storage.size)
            child.storage.opacity = storage.opacity
            child.storage.blendMode = storage.blendMode
            try content(&child)
            return
        }
        encoreCGContextSaveGState(context)
        defer { encoreCGContextRestoreGState(context) }
        var child = GraphicsContext(cgContext: context, size: storage.size)
        child.storage.opacity = storage.opacity
        child.storage.blendMode = storage.blendMode
        try content(&child)
    }

    public func fill(_ path: Path, with shading: Shading, style: FillStyle = FillStyle()) {
        guard let context = storage.cgContext else { return }
        encoreCGContextSaveGState(context)
        defer { encoreCGContextRestoreGState(context) }
        prepare(context)
        drawShading(shading, in: path.cgPath, evenOdd: style.isEOFilled, antialiased: style.isAntialiased, context: context)
    }

    public func stroke(_ path: Path, with shading: Shading, lineWidth: CGFloat = 1) {
        guard lineWidth > 0, let context = storage.cgContext else { return }
        encoreCGContextSaveGState(context)
        defer { encoreCGContextRestoreGState(context) }
        prepare(context)
        drawShading(shading, in: path.strokedPath(StrokeStyle(lineWidth: lineWidth)).cgPath, evenOdd: false, antialiased: true, context: context)
    }

    public func stroke(_ path: Path, with shading: Shading, style: StrokeStyle) {
        guard let context = storage.cgContext else { return }
        encoreCGContextSaveGState(context)
        defer { encoreCGContextRestoreGState(context) }
        prepare(context)
        drawShading(shading, in: path.strokedPath(style).cgPath, evenOdd: false, antialiased: true, context: context)
    }

    public func draw(_ image: ResolvedImage, in rect: CGRect, style: FillStyle = FillStyle()) {
        guard let shading = image.shading, let context = storage.cgContext else { return }
        encoreCGContextSaveGState(context)
        defer { encoreCGContextRestoreGState(context) }
        prepare(context)
        drawShading(shading, in: CGPath(rect: rect, transform: nil), evenOdd: false, antialiased: style.isAntialiased, context: context)
    }

    public func draw(_ image: ResolvedImage, at point: CGPoint, anchor: UnitPoint = .center) {
        let origin = CGPoint(x: point.x - image.size.width * anchor.x,
                             y: point.y - image.size.height * anchor.y)
        draw(image, in: CGRect(origin: origin, size: image.size))
    }

    public func draw(_ image: Image, in rect: CGRect, style: FillStyle = FillStyle()) {
        draw(resolve(image), in: rect, style: style)
    }

    public func draw(_ image: Image, at point: CGPoint, anchor: UnitPoint = .center) {
        draw(resolve(image), at: point, anchor: anchor)
    }

    public func draw(_ text: ResolvedText, in rect: CGRect) {}
    public func draw(_ text: ResolvedText, at point: CGPoint, anchor: UnitPoint = .center) {}
    public func draw(_ text: Text, in rect: CGRect) {}
    public func draw(_ text: Text, at point: CGPoint, anchor: UnitPoint = .center) {}

    private func prepare(_ context: CGContext) {
        context.setBlendMode(CGBlendMode(rawValue: storage.blendMode.rawValue) ?? .normal)
        encoreCGContextSetAlpha(context, CGFloat(storage.opacity))
    }

    private func drawShading(_ shading: Shading,
                             in path: CGPath,
                             evenOdd: Bool,
                             antialiased: Bool,
                             context: CGContext) {
        encoreCGContextSetShouldAntialias(context, antialiased)
        switch shading.kind {
        case .empty:
            return
        case .color(let color):
            encoreCGContextSetFillColorWithColor(context, encoreCGColor(color))
            encoreCGContextAddPath(context, path)
            if evenOdd {
                encoreCGContextEOFillPath(context)
            } else {
                encoreCGContextFillPath(context)
            }
        case let .linear(gradient, startPoint, endPoint, options):
            guard let cgGradient = encoreCGGradient(from: gradient) else { return }
            encoreCGContextSaveGState(context)
            encoreCGContextAddPath(context, path)
            if evenOdd {
                encoreCGContextEOClip(context)
            } else {
                encoreCGContextClip(context)
            }
            context.drawLinearGradient(cgGradient,
                                       start: startPoint,
                                       end: endPoint,
                                       options: encoreGradientOptions(options))
            encoreCGContextRestoreGState(context)
        case let .radial(gradient, center, startRadius, endRadius, options):
            guard let cgGradient = encoreCGGradient(from: gradient) else { return }
            encoreCGContextSaveGState(context)
            encoreCGContextAddPath(context, path)
            if evenOdd {
                encoreCGContextEOClip(context)
            } else {
                encoreCGContextClip(context)
            }
            context.drawRadialGradient(cgGradient,
                                       startCenter: center,
                                       startRadius: startRadius,
                                       endCenter: center,
                                       endRadius: endRadius,
                                       options: encoreGradientOptions(options))
            encoreCGContextRestoreGState(context)
        }
    }
}

private func encoreCGColor(_ color: Color) -> CGColor {
    if #available(iOS 14.0, *) {
        return UIColor(color).cgColor
    }
    return UIColor.black.cgColor
}

private func encoreCGGradient(from gradient: Gradient) -> CGGradient? {
    let stops = gradient.stops
    guard !stops.isEmpty else { return nil }
    let colors = stops.map { encoreCGColor($0.color) } as CFArray
    let locations = stops.map { $0.location }
    let space = encoreCGColorSpaceCreateDeviceRGB()
    return locations.withUnsafeBufferPointer { buffer in
        encoreCGGradientCreateWithColors(space, colors, buffer.baseAddress)
    }
}

private func encoreGradientOptions(_ options: GraphicsContext.GradientOptions) -> CGGradientDrawingOptions {
    if options.contains(.`repeat`) || options.contains(.mirror) {
        return [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    }
    return []
}

// MARK: - Canvas

public struct Canvas<Symbols>: View where Symbols: View {
    public var symbols: Symbols
    public var renderer: (inout GraphicsContext, CGSize) -> Void
    public var isOpaque: Bool
    public var colorMode: ColorRenderingMode
    public var rendersAsynchronously: Bool

    public init(opaque: Bool = false,
                colorMode: ColorRenderingMode = .nonLinear,
                rendersAsynchronously: Bool = false,
                renderer: @escaping (inout GraphicsContext, CGSize) -> Void,
                @ViewBuilder symbols: () -> Symbols) {
        self.isOpaque = opaque
        self.colorMode = colorMode
        self.rendersAsynchronously = rendersAsynchronously
        self.renderer = renderer
        self.symbols = symbols()
    }

    public var body: some View {
        GeometryReader { proxy in
            EncoreCanvasUIViewRepresentable(renderer: renderer)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }
}

extension Canvas where Symbols == EmptyView {
    public init(opaque: Bool = false,
                colorMode: ColorRenderingMode = .nonLinear,
                rendersAsynchronously: Bool = false,
                renderer: @escaping (inout GraphicsContext, CGSize) -> Void) {
        self.init(opaque: opaque,
                  colorMode: colorMode,
                  rendersAsynchronously: rendersAsynchronously,
                  renderer: renderer,
                  symbols: { EmptyView() })
    }
}

private struct EncoreCanvasUIViewRepresentable: UIViewRepresentable {
    let renderer: (inout GraphicsContext, CGSize) -> Void

    func makeUIView(context: Context) -> EncoreCanvasUIView {
        let view = EncoreCanvasUIView(frame: .zero)
        view.renderer = renderer
        return view
    }

    func updateUIView(_ uiView: EncoreCanvasUIView, context: Context) {
        uiView.renderer = renderer
        uiView.setNeedsDisplay()
    }
}

private final class EncoreCanvasUIView: UIView {
    var renderer: (inout GraphicsContext, CGSize) -> Void = { _, _ in }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentMode = .redraw
        clipsToBounds = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = .clear
        contentMode = .redraw
        clipsToBounds = true
    }

    override func draw(_ rect: CGRect) {
        guard let cgContext = UIGraphicsGetCurrentContext() else { return }
        let size = bounds.size
        var context = GraphicsContext(cgContext: cgContext, size: size)
        renderer(&context, size)
    }
}

// MARK: - Timeline

public protocol TimelineSchedule {
    typealias Mode = TimelineScheduleMode
    associatedtype Entries: Sequence where Entries.Element == Date
    func entries(from startDate: Date, mode: Mode) -> Entries
}

public enum TimelineScheduleMode: Equatable, Hashable, Sendable {
    case normal
    case lowFrequency
}

public struct AnimationTimelineSchedule: TimelineSchedule, Sendable {
    fileprivate let minimumInterval: Double?
    fileprivate let paused: Bool

    public init(minimumInterval: Double? = nil, paused: Bool = false) {
        self.minimumInterval = minimumInterval
        self.paused = paused
    }

    public func entries(from start: Date, mode: TimelineScheduleMode) -> Entries {
        Entries(nextDate: start,
                step: max(minimumInterval ?? (1.0 / 60.0), 1.0 / 120.0),
                paused: paused)
    }

    public struct Entries: Sequence, IteratorProtocol, Sendable {
        fileprivate var nextDate: Date
        fileprivate let step: Double
        fileprivate let paused: Bool

        public mutating func next() -> Date? {
            guard !paused else { return nil }
            let current = nextDate
            nextDate = nextDate.addingTimeInterval(step)
            return current
        }

        public typealias Element = Date
    }
}

public struct PeriodicTimelineSchedule: TimelineSchedule, Sendable {
    fileprivate let startDate: Date
    fileprivate let interval: TimeInterval

    public init(from startDate: Date, by interval: TimeInterval) {
        self.startDate = startDate
        self.interval = interval
    }

    public func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries {
        var first = startDate
        if interval > 0 {
            let delta = startDate.timeIntervalSince(self.startDate)
            if delta > 0 {
                let steps = (delta / interval).rounded(.up)
                first = self.startDate.addingTimeInterval(steps * interval)
            } else {
                first = self.startDate
            }
        }
        return Entries(nextDate: first, interval: interval)
    }

    public struct Entries: Sequence, IteratorProtocol, Sendable {
        fileprivate var nextDate: Date?
        fileprivate let interval: TimeInterval

        public mutating func next() -> Date? {
            guard let current = nextDate else { return nil }
            nextDate = interval > 0 ? current.addingTimeInterval(interval) : nil
            return current
        }

        public typealias Element = Date
    }
}

public struct EveryMinuteTimelineSchedule: TimelineSchedule, Sendable {
    public init() {}

    public func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries {
        let seconds = startDate.timeIntervalSinceReferenceDate
        let minute = 60.0
        let next = Date(timeIntervalSinceReferenceDate: ceil(seconds / minute) * minute)
        return Entries(nextDate: next)
    }

    public struct Entries: Sequence, IteratorProtocol, Sendable {
        fileprivate var nextDate: Date

        public mutating func next() -> Date? {
            let current = nextDate
            nextDate = nextDate.addingTimeInterval(60)
            return current
        }

        public typealias Element = Date
    }
}

extension TimelineSchedule where Self == AnimationTimelineSchedule {
    public static var animation: AnimationTimelineSchedule {
        AnimationTimelineSchedule()
    }

    public static func animation(minimumInterval: Double? = nil, paused: Bool = false) -> AnimationTimelineSchedule {
        AnimationTimelineSchedule(minimumInterval: minimumInterval, paused: paused)
    }
}

extension TimelineSchedule where Self == PeriodicTimelineSchedule {
    public static func periodic(from startDate: Date, by interval: TimeInterval) -> PeriodicTimelineSchedule {
        PeriodicTimelineSchedule(from: startDate, by: interval)
    }
}

extension TimelineSchedule where Self == EveryMinuteTimelineSchedule {
    public static var everyMinute: EveryMinuteTimelineSchedule {
        EveryMinuteTimelineSchedule()
    }
}

public struct TimelineView<Schedule, Content> where Schedule: TimelineSchedule {
    public struct Context {
        public enum Cadence: Comparable, Hashable, Sendable {
            case live
            case seconds
            case minutes

            private var order: Int {
                switch self {
                case .live: return 0
                case .seconds: return 1
                case .minutes: return 2
                }
            }

            public static func < (a: Cadence, b: Cadence) -> Bool {
                a.order < b.order
            }
        }

        public let date: Date
        public let cadence: Cadence

        fileprivate init(date: Date, cadence: Cadence) {
            self.date = date
            self.cadence = cadence
        }
    }

    fileprivate let schedule: Schedule
    fileprivate let content: (Context) -> Content
}

public typealias TimelineViewDefaultContext = TimelineView<EveryMinuteTimelineSchedule, Never>.Context

extension TimelineView: View where Content: View {
    public init(_ schedule: Schedule,
                @ViewBuilder content: @escaping (TimelineView<Schedule, Content>.Context) -> Content) {
        self.schedule = schedule
        self.content = content
    }

    public var body: some View {
        EncoreTimelineHost(schedule: schedule, content: content)
    }
}

private struct EncoreTimelineHost<Schedule: TimelineSchedule, Content: View>: View {
    let schedule: Schedule
    let content: (TimelineView<Schedule, Content>.Context) -> Content

    @State private var date: Date = Date()
    @State private var timer: Timer? = nil

    init(schedule: Schedule,
         content: @escaping (TimelineView<Schedule, Content>.Context) -> Content) {
        self.schedule = schedule
        self.content = content
    }

    var body: some View {
        content(TimelineView<Schedule, Content>.Context(date: date, cadence: cadence))
            .onAppear { startTimer() }
            .onDisappear { stopTimer() }
    }

    private var cadence: TimelineView<Schedule, Content>.Context.Cadence {
        if schedule is AnimationTimelineSchedule { return .live }
        if schedule is EveryMinuteTimelineSchedule { return .minutes }
        if let periodic = schedule as? PeriodicTimelineSchedule {
            return periodic.interval < 60 ? .seconds : .minutes
        }
        return .seconds
    }

    private func startTimer() {
        stopTimer()
        date = Date()

        let interval: TimeInterval
        if let animation = schedule as? AnimationTimelineSchedule {
            if animation.paused { return }
            interval = max(animation.minimumInterval ?? (1.0 / 60.0), 1.0 / 120.0)
        } else if let periodic = schedule as? PeriodicTimelineSchedule {
            guard periodic.interval > 0 else { return }
            interval = max(periodic.interval, 0.05)
        } else if schedule is EveryMinuteTimelineSchedule {
            interval = 60
        } else {
            interval = 1
        }

        let timer = Timer(timeInterval: interval, repeats: true) { _ in
            self.date = Date()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }
}

// MARK: - Material

public struct Material: ShapeStyle {
    fileprivate enum Kind: UInt8, Sendable {
        case ultraThin
        case thin
        case regular
        case thick
        case ultraThick
        case bar
    }

    fileprivate let kind: Kind

    fileprivate init(_ kind: Kind) {
        self.kind = kind
    }

    public static let ultraThin: Material = Material(Kind.ultraThin)
    public static let thin: Material = Material(Kind.thin)
    public static let regular: Material = Material(Kind.regular)
    public static let thick: Material = Material(Kind.thick)
    public static let ultraThick: Material = Material(Kind.ultraThick)
    public static let bar: Material = Material(Kind.bar)

    @available(iOS 13.0, *)
    public static func _makeView<S: Shape>(
        view: _GraphValue<_ShapeView<S, Material>>,
        inputs: _ViewInputs
    ) -> _ViewOutputs {
        _ShapeView<S, Material>._makeView(view: view, inputs: inputs)
    }

}

// MARK: - EllipticalGradient

public struct EllipticalGradient: ShapeStyle, View {
    fileprivate let gradient: Gradient
    fileprivate let center: UnitPoint
    fileprivate let startRadiusFraction: CGFloat
    fileprivate let endRadiusFraction: CGFloat

    public init(gradient: Gradient,
                center: UnitPoint = .center,
                startRadiusFraction: CGFloat = 0,
                endRadiusFraction: CGFloat = 0.5) {
        self.gradient = gradient
        self.center = center
        self.startRadiusFraction = startRadiusFraction
        self.endRadiusFraction = endRadiusFraction
    }

    public init(colors: [Color],
                center: UnitPoint = .center,
                startRadiusFraction: CGFloat = 0,
                endRadiusFraction: CGFloat = 0.5) {
        self.init(gradient: Gradient(colors: colors),
                  center: center,
                  startRadiusFraction: startRadiusFraction,
                  endRadiusFraction: endRadiusFraction)
    }

    public init(stops: [Gradient.Stop],
                center: UnitPoint = .center,
                startRadiusFraction: CGFloat = 0,
                endRadiusFraction: CGFloat = 0.5) {
        self.init(gradient: Gradient(stops: stops),
                  center: center,
                  startRadiusFraction: startRadiusFraction,
                  endRadiusFraction: endRadiusFraction)
    }

    public var body: some View {
        GeometryReader { proxy in
            let side = max(min(proxy.size.width, proxy.size.height), 0)
            RadialGradient(gradient: gradient,
                           center: center,
                           startRadius: startRadiusFraction * side,
                           endRadius: endRadiusFraction * side)
        }
    }

    @available(iOS 13.0, *)
    public static func _makeView<S: Shape>(
        view: _GraphValue<_ShapeView<S, EllipticalGradient>>,
        inputs: _ViewInputs
    ) -> _ViewOutputs {
        _ShapeView<S, EllipticalGradient>._makeView(view: view, inputs: inputs)
    }

}
