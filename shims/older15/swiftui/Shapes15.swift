// Shapes and shape styles of iOS 16 for iOS 15.
import SwiftUI

@frozen public struct RectangleCornerRadii: Equatable, Animatable, Sendable {
    @usableFromInline var topLeft: CGFloat
    @usableFromInline var topRight: CGFloat
    @usableFromInline var bottomRight: CGFloat
    @usableFromInline var bottomLeft: CGFloat
    @usableFromInline init(topLeft: CGFloat, topRight: CGFloat, bottomRight: CGFloat, bottomLeft: CGFloat) {
        (self.topLeft, self.topRight, self.bottomRight, self.bottomLeft) = (topLeft, topRight, bottomRight, bottomLeft)
    }
    public typealias AnimatableData = AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>>
    public var animatableData: AnimatableData {
        get { AnimatablePair(AnimatablePair(topLeft, topRight), AnimatablePair(bottomRight, bottomLeft)) }
        set { (topLeft, topRight, bottomRight, bottomLeft) = (newValue.first.first, newValue.first.second, newValue.second.first, newValue.second.second) }
    }
    public static func == (a: Self, b: Self) -> Bool {
        a.topLeft == b.topLeft && a.topRight == b.topRight && a.bottomRight == b.bottomRight && a.bottomLeft == b.bottomLeft
    }
}

func uneven(_ rect: CGRect, _ radii: EncoreSwiftUI16::RectangleCornerRadii, _ style: RoundedCornerStyle) -> Path {
    guard rect.width > 0, rect.height > 0, !rect.isInfinite, !rect.isNull else { return Path() }
    let limit = min(rect.width, rect.height) / 2
    func limited(_ radius: CGFloat) -> CGFloat { min(max(radius, 0), limit) }
    let (tl, tr, br, bl) = (limited(radii.topLeft), limited(radii.topRight), limited(radii.bottomRight), limited(radii.bottomLeft))
    if tl == tr, tr == br, br == bl { return Path(roundedRect: rect, cornerRadius: tl, style: style) }
    // Continuous corners start before the circle does; this is the curve UIKit draws, with its published factors.
    func corner(_ path: inout Path, _ at: CGPoint, _ from: CGVector, _ to: CGVector, _ r: CGFloat) {
        func point(_ a: CGFloat, _ b: CGFloat) -> CGPoint { CGPoint(x: at.x + (from.dx * a + to.dx * b) * r, y: at.y + (from.dy * a + to.dy * b) * r) }
        guard r > 0 else { return path.addLine(to: at) }
        let reach: CGFloat = style == .continuous ? min(1.528665, limit / r) : 1
        path.addLine(to: point(reach, 0))
        if style == .continuous, reach > 1.5 {
            path.addCurve(to: point(0.63149379, 0.07491139), control1: point(1.08849296, 0), control2: point(0.86840694, 0))
            path.addCurve(to: point(0.07491139, 0.63149379), control1: point(0.37282383, 0.16905956), control2: point(0.16905956, 0.37282383))
            path.addCurve(to: point(0, reach), control1: point(0, 0.86840694), control2: point(0, 1.08849296))
        } else {
            path.addCurve(to: point(0, reach), control1: point(reach * 0.4477152, 0), control2: point(0, reach * 0.4477152))
        }
    }
    var path = Path()
    path.move(to: CGPoint(x: rect.midX, y: rect.minY))
    corner(&path, CGPoint(x: rect.maxX, y: rect.minY), CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: 1), tr)
    corner(&path, CGPoint(x: rect.maxX, y: rect.maxY), CGVector(dx: 0, dy: -1), CGVector(dx: -1, dy: 0), br)
    corner(&path, CGPoint(x: rect.minX, y: rect.maxY), CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: -1), bl)
    corner(&path, CGPoint(x: rect.minX, y: rect.minY), CGVector(dx: 0, dy: 1), CGVector(dx: 1, dy: 0), tl)
    path.closeSubpath()
    return path
}

@frozen public struct UnevenRoundedRectangle: Shape {
    public var cornerRadii: EncoreSwiftUI16::RectangleCornerRadii
    public var style: RoundedCornerStyle
    @inlinable public init(cornerRadii: EncoreSwiftUI16::RectangleCornerRadii, style: RoundedCornerStyle = .continuous) { (self.cornerRadii, self.style) = (cornerRadii, style) }
    nonisolated public func path(in rect: CGRect) -> Path { uneven(rect, cornerRadii, style) }
    nonisolated public var animatableData: EncoreSwiftUI16::RectangleCornerRadii.AnimatableData {
        get { cornerRadii.animatableData }
        set { cornerRadii.animatableData = newValue }
    }
}
extension UnevenRoundedRectangle: InsettableShape {
    @inlinable nonisolated public func inset(by amount: CGFloat) -> some InsettableShape { _Inset(base: self, amount: amount) }
    @frozen @usableFromInline struct _Inset: InsettableShape {
        @usableFromInline var base: EncoreSwiftUI16::UnevenRoundedRectangle
        @usableFromInline var amount: CGFloat
        @inlinable init(base: EncoreSwiftUI16::UnevenRoundedRectangle, amount: CGFloat) { (self.base, self.amount) = (base, amount) }
        @usableFromInline nonisolated func path(in rect: CGRect) -> Path {
            var radii = base.cornerRadii
            radii.topLeft = max(radii.topLeft - amount, 0)
            radii.topRight = max(radii.topRight - amount, 0)
            radii.bottomRight = max(radii.bottomRight - amount, 0)
            radii.bottomLeft = max(radii.bottomLeft - amount, 0)
            return uneven(rect.insetBy(dx: amount, dy: amount), radii, base.style)
        }
        @usableFromInline nonisolated var animatableData: AnimatablePair<EncoreSwiftUI16::RectangleCornerRadii.AnimatableData, CGFloat> {
            get { AnimatablePair(base.animatableData, amount) }
            set { (base.animatableData, amount) = (newValue.first, newValue.second) }
        }
        @inlinable nonisolated func inset(by amount: CGFloat) -> Self { var copy = self; copy.amount += amount; return copy }
    }
}

@usableFromInline class AnyShapeBox: @unchecked Sendable {
    init() {}
    func path(_ rect: CGRect) -> Path { fatalError() }
    func size(_ proposal: ProposedViewSize) -> CGSize { proposal.replacingUnspecifiedDimensions() }
    var data: _AnyAnimatableData { fatalError() }
    func with(_ data: _AnyAnimatableData) -> AnyShapeBox { fatalError() }
}
final class EncoreShapeBox<S: Shape>: AnyShapeBox, @unchecked Sendable {
    var shape: S
    init(_ shape: S) { self.shape = shape }
    override func path(_ rect: CGRect) -> Path { shape.path(in: rect) }
    override var data: _AnyAnimatableData { _AnyAnimatableData(shape.animatableData) }
    override func with(_ data: _AnyAnimatableData) -> AnyShapeBox {
        guard let value = data.value as? S.AnimatableData else { return self }
        let copy = EncoreShapeBox(shape)
        copy.shape.animatableData = value
        return copy
    }
}
@frozen public struct AnyShape: Shape, @unchecked Sendable {
    var storage: AnyShapeBox
    public init<S: Shape>(_ shape: S) { storage = EncoreShapeBox(shape) }
    nonisolated public func path(in rect: CGRect) -> Path { storage.path(rect) }
    public typealias AnimatableData = _AnyAnimatableData
    nonisolated public var animatableData: AnimatableData {
        get { storage.data }
        set { storage = storage.with(newValue) }
    }
}
extension Shape {
    // Shape.sizeThatFits(_:), which the shapes here refer to under Apple's name: aliases15.txt gives it that name.
    @_silgen_name("encore15_shape_size") nonisolated public func encoreSizeThatFits(_ proposal: ProposedViewSize) -> CGSize { proposal.replacingUnspecifiedDimensions() }
}

// MARK: - Shadows inside of a style. iOS 15 draws the style without them.

public struct ShadowStyle: Equatable, Sendable {
    let inner: Bool, color: Color, radius, x, y: CGFloat
    public static func drop(color: Color = .init(.sRGBLinear, white: 0, opacity: 0.33), radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> ShadowStyle {
        ShadowStyle(inner: false, color: color, radius: radius, x: x, y: y)
    }
    public static func inner(color: Color = .init(.sRGBLinear, white: 0, opacity: 0.55), radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> ShadowStyle {
        ShadowStyle(inner: true, color: color, radius: radius, x: x, y: y)
    }
}
@frozen public struct _ShadowShapeStyle<Style: ShapeStyle>: ShapeStyle, EncoreDrawnStyle {
    @usableFromInline var style: Style
    @usableFromInline var shadowStyle: ShadowStyle
    @inlinable init(style: Style, shadowStyle: ShadowStyle) { (self.style, self.shadowStyle) = (style, shadowStyle) }
    var drawn: Style { style }
}
extension ShapeStyle {
    // Without it the program called a placeholder and copied a style out of nowhere (PandaMessage, issue 236).
    nonisolated public func shadow(_ style: EncoreSwiftUI16::ShadowStyle) -> some ShapeStyle { EncoreSwiftUI16::_ShadowShapeStyle(style: self, shadowStyle: style) }
}

extension Gradient {
    public struct ColorSpace: Hashable, Sendable {
        let kind: UInt8
        public static let device = ColorSpace(kind: 0)
        public static let perceptual = ColorSpace(kind: 1)
    }
}

// MARK: - The gradient of a color

@usableFromInline class AnyGradientBox: @unchecked Sendable {
    let gradient: Gradient
    init(_ gradient: Gradient) { self.gradient = gradient }
}
@frozen public struct AnyGradient: Hashable, ShapeStyle, EncoreDrawnStyle, @unchecked Sendable {
    var provider: AnyGradientBox
    public init(_ gradient: Gradient) { provider = AnyGradientBox(gradient) }
    var drawn: LinearGradient { LinearGradient(gradient: provider.gradient, startPoint: .top, endPoint: .bottom) }
    public static func == (a: Self, b: Self) -> Bool { a.provider.gradient == b.provider.gradient }
    public func hash(into hasher: inout Hasher) { hasher.combine(provider.gradient.stops.count) }      // Gradient cannot be hashed there
    public func colorSpace(_ space: Gradient.EncoreSwiftUI16::ColorSpace) -> EncoreSwiftUI16::AnyGradient { self }
}
extension Gradient { public func colorSpace(_ space: Gradient.EncoreSwiftUI16::ColorSpace) -> EncoreSwiftUI16::AnyGradient { EncoreSwiftUI16::AnyGradient(self) } }
extension Color {
    public var gradient: EncoreSwiftUI16::AnyGradient {
        // iOS 16 goes from a somewhat lighter shade to the color itself.
        var (h, s, b, a) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
        guard UIColor(self).getHue(&h, saturation: &s, brightness: &b, alpha: &a) else { return EncoreSwiftUI16::AnyGradient(Gradient(colors: [self, self])) }
        return EncoreSwiftUI16::AnyGradient(Gradient(colors: [Color(hue: h, saturation: s * 0.8, brightness: min(b * 1.08 + 0.03, 1), opacity: a), self]))
    }
}
@frozen public struct _AnyLinearGradient: ShapeStyle, EncoreDrawnStyle {
    @usableFromInline var gradient: EncoreSwiftUI16::AnyGradient
    @usableFromInline var startPoint: UnitPoint
    @usableFromInline var endPoint: UnitPoint
    @inlinable init(gradient: EncoreSwiftUI16::AnyGradient, startPoint: UnitPoint, endPoint: UnitPoint) { (self.gradient, self.startPoint, self.endPoint) = (gradient, startPoint, endPoint) }
    var drawn: LinearGradient { LinearGradient(gradient: gradient.provider.gradient, startPoint: startPoint, endPoint: endPoint) }
}
@frozen public struct _AnyRadialGradient: ShapeStyle, EncoreDrawnStyle {
    @usableFromInline var gradient: EncoreSwiftUI16::AnyGradient
    @usableFromInline var center: UnitPoint
    @usableFromInline var startRadius: CGFloat
    @usableFromInline var endRadius: CGFloat
    @inlinable init(gradient: EncoreSwiftUI16::AnyGradient, center: UnitPoint, startRadius: CGFloat, endRadius: CGFloat) { (self.gradient, self.center, self.startRadius, self.endRadius) = (gradient, center, startRadius, endRadius) }
    var drawn: RadialGradient { RadialGradient(gradient: gradient.provider.gradient, center: center, startRadius: startRadius, endRadius: endRadius) }
}
@frozen public struct _AnyEllipticalGradient: ShapeStyle, EncoreDrawnStyle {
    @usableFromInline var gradient: EncoreSwiftUI16::AnyGradient
    @usableFromInline var center: UnitPoint
    @usableFromInline var startRadiusFraction: CGFloat
    @usableFromInline var endRadiusFraction: CGFloat
    @inlinable init(gradient: EncoreSwiftUI16::AnyGradient, center: UnitPoint = .center, startRadiusFraction: CGFloat, endRadiusFraction: CGFloat) { (self.gradient, self.center, self.startRadiusFraction, self.endRadiusFraction) = (gradient, center, startRadiusFraction, endRadiusFraction) }
    var drawn: EllipticalGradient { EllipticalGradient(gradient: gradient.provider.gradient, center: center, startRadiusFraction: startRadiusFraction, endRadiusFraction: endRadiusFraction) }
}
@frozen public struct _AnyAngularGradient: ShapeStyle, EncoreDrawnStyle {
    @usableFromInline var gradient: EncoreSwiftUI16::AnyGradient
    @usableFromInline var center: UnitPoint
    @usableFromInline var startAngle: Angle
    @usableFromInline var endAngle: Angle
    @usableFromInline init(gradient: EncoreSwiftUI16::AnyGradient, center: UnitPoint, startAngle: Angle, endAngle: Angle) { (self.gradient, self.center, self.startAngle, self.endAngle) = (gradient, center, startAngle, endAngle) }
    var drawn: AngularGradient { AngularGradient(gradient: gradient.provider.gradient, center: center, startAngle: startAngle, endAngle: endAngle) }
}
