// The corners of iOS 26: shapes whose corners follow those of what they are in. Without it a concentric corner has the least radius that was
// asked for, or that of a card. And the view that debug builds wrap others in. Module SwiftUI (module-abi-name), for iOS 16 and 17.
import SwiftUI

extension Edge {
    public enum Corner: Int8, Hashable, CaseIterable, Sendable {
        case topLeading, topTrailing, bottomLeading, bottomTrailing

        public struct Set: OptionSet, Hashable, Sendable {
            public let rawValue: Int8
            public init(rawValue: Int8) { self.rawValue = rawValue }
            public init(_ corner: Edge.EncoreGlass::Corner) { rawValue = 1 << corner.rawValue }
            public static let none = Self(rawValue: 0), topLeading = Self(rawValue: 1), topTrailing = Self(rawValue: 2)
            public static let bottomLeading = Self(rawValue: 4), bottomTrailing = Self(rawValue: 8)
            public static let all = Self(rawValue: 15), leading = Self(rawValue: 5), trailing = Self(rawValue: 10)
            public static let top = Self(rawValue: 3), bottom = Self(rawValue: 12)
            public func contains(_ corner: Edge.EncoreGlass::Corner) -> Bool { rawValue & 1 << corner.rawValue != 0 }
        }
    }
}

extension Edge.EncoreGlass::Corner {
    public struct Style: Sendable, Hashable, Animatable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral {
        var amount: CGFloat
        var follows = false
        var radius: CGFloat { amount }
        public init(floatLiteral value: Float) { amount = CGFloat(value) }
        public init(integerLiteral value: Int) { amount = CGFloat(value) }
        init(_ amount: CGFloat, follows: Bool) { self.amount = amount; self.follows = follows }
        public static func fixed(_ radius: CGFloat) -> Self { Self(radius, follows: false) }
        public static var concentric: Self { Self(0, follows: true) }
        public static func concentric(minimum: Self? = nil) -> Self { Self(minimum?.amount ?? 0, follows: true) }
        func resolved(limit: CGFloat) -> CGFloat {
            let fallback = follows ? min(24, limit * 0.7) : 0
            return min(limit, max(fallback, amount.isFinite ? max(0, amount) : 0))
        }
        public var animatableData: AnimatableData {
            get { AnimatableData(value: Double(amount)) }
            set { amount = CGFloat(newValue.value) }
        }
        public struct AnimatableData: VectorArithmetic, Sendable {
            var value: Double
            public static var zero: AnimatableData { AnimatableData(value: 0) }
            public static func + (a: AnimatableData, b: AnimatableData) -> AnimatableData { AnimatableData(value: a.value + b.value) }
            public static func - (a: AnimatableData, b: AnimatableData) -> AnimatableData { AnimatableData(value: a.value - b.value) }
            public mutating func scale(by rhs: Double) { value *= rhs }
            public var magnitudeSquared: Double { value * value }
        }
    }
}

public struct RoundedRectangularShapeCorners: Sendable, Hashable, Animatable {
    public var topLeading, bottomLeading, topTrailing, bottomTrailing: Edge.EncoreGlass::Corner.Style
    public init(topLeading: Edge.EncoreGlass::Corner.Style = 0, topTrailing: Edge.EncoreGlass::Corner.Style = 0,
                bottomLeading: Edge.EncoreGlass::Corner.Style = 0, bottomTrailing: Edge.EncoreGlass::Corner.Style = 0) {
        self.topLeading = topLeading; self.topTrailing = topTrailing; self.bottomLeading = bottomLeading; self.bottomTrailing = bottomTrailing
    }
    public init(all: Edge.EncoreGlass::Corner.Style) { self.init(topLeading: all, topTrailing: all, bottomLeading: all, bottomTrailing: all) }
    public static func fixed(_ radius: CGFloat) -> Self { Self(all: .fixed(radius)) }
    public static var concentric: Self { Self(all: .concentric) }
    public static func concentric(minimum: Edge.EncoreGlass::Corner.Style? = nil) -> Self { Self(all: .concentric(minimum: minimum)) }
    public subscript(corner: Edge.EncoreGlass::Corner) -> Edge.EncoreGlass::Corner.Style {
        switch corner {
        case .topLeading: return topLeading
        case .topTrailing: return topTrailing
        case .bottomLeading: return bottomLeading
        case .bottomTrailing: return bottomTrailing
        }
    }
    public var animatableData: AnimatableData {
        get { AnimatableData(values: SIMD4(Double(topLeading.amount), Double(topTrailing.amount), Double(bottomLeading.amount), Double(bottomTrailing.amount))) }
        set {
            topLeading.amount = CGFloat(newValue.values[0]); topTrailing.amount = CGFloat(newValue.values[1])
            bottomLeading.amount = CGFloat(newValue.values[2]); bottomTrailing.amount = CGFloat(newValue.values[3])
        }
    }
    public struct AnimatableData: Equatable, VectorArithmetic, Sendable {
        var values: SIMD4<Double>
        public static var zero: AnimatableData { AnimatableData(values: .zero) }
        public static func + (a: AnimatableData, b: AnimatableData) -> AnimatableData { AnimatableData(values: a.values + b.values) }
        public static func - (a: AnimatableData, b: AnimatableData) -> AnimatableData { AnimatableData(values: a.values - b.values) }
        public mutating func scale(by rhs: Double) { values *= rhs }
        public var magnitudeSquared: Double { (values * values).sum() }
    }

    func path(in rect: CGRect) -> Path {
        guard !rect.isEmpty, !rect.isInfinite else { return Path() }
        let limit = min(rect.width, rect.height) / 2
        let tl = topLeading.resolved(limit: limit), tr = topTrailing.resolved(limit: limit)
        let bl = bottomLeading.resolved(limit: limit), br = bottomTrailing.resolved(limit: limit)
        // Radii that do not fit are made smaller together, as UIBezierPath and CSS do.
        let sums = [tl + tr, bl + br].map { $0 / max(rect.width, 0.001) }
            + [tl + bl, tr + br].map { $0 / max(rect.height, 0.001) }
        let scale = 1 / max(1, sums.max() ?? 1)
        return UnevenRoundedRectangle(topLeadingRadius: tl * scale, bottomLeadingRadius: bl * scale,
                                      bottomTrailingRadius: br * scale, topTrailingRadius: tr * scale, style: .continuous).path(in: rect)
    }
}

public protocol RoundedRectangularShape: InsettableShape {
    typealias Corners = EncoreGlass::RoundedRectangularShapeCorners
    func corners(in size: CGSize?) -> Corners?
}
extension RoundedRectangle: EncoreGlass::RoundedRectangularShape {
    public func corners(in size: CGSize?) -> EncoreGlass::RoundedRectangularShapeCorners? { .fixed(min(cornerSize.width, cornerSize.height)) }
}
extension UnevenRoundedRectangle: EncoreGlass::RoundedRectangularShape {
    public func corners(in size: CGSize?) -> EncoreGlass::RoundedRectangularShapeCorners? {
        EncoreGlass::RoundedRectangularShapeCorners(topLeading: .fixed(cornerRadii.topLeading), topTrailing: .fixed(cornerRadii.topTrailing),
                bottomLeading: .fixed(cornerRadii.bottomLeading), bottomTrailing: .fixed(cornerRadii.bottomTrailing))
    }
}
extension Rectangle: EncoreGlass::RoundedRectangularShape {
    public func corners(in size: CGSize?) -> EncoreGlass::RoundedRectangularShapeCorners? { .fixed(0) }
}
extension Capsule: EncoreGlass::RoundedRectangularShape {
    public func corners(in size: CGSize?) -> EncoreGlass::RoundedRectangularShapeCorners? { size.map { .fixed(min($0.width, $0.height) / 2) } }
}
extension Circle: EncoreGlass::RoundedRectangularShape {
    public func corners(in size: CGSize?) -> EncoreGlass::RoundedRectangularShapeCorners? { size.map { .fixed(min($0.width, $0.height) / 2) } }
}

nonisolated public struct _ContainerRoundedRectangularShapeModifier<Shape: EncoreGlass::RoundedRectangularShape>: ViewModifier {
    public var shape: Shape
    nonisolated public init(shape: Shape) { self.shape = shape }
    public func body(content: Content) -> some View { content.modifier(_ContainerShapeModifier(shape: shape)) }
}

public struct ConcentricRectangle: Shape, Animatable, Sendable {
    public typealias CornerStyle = Edge.EncoreGlass::Corner.Style
    var corners: EncoreGlass::RoundedRectangularShapeCorners
    var isUniform = false
    public init() { corners = .concentric }
    public init(corners: Edge.EncoreGlass::Corner.Style, isUniform: Bool = false) { self.corners = .init(all: corners); self.isUniform = isUniform }
    public init(topLeadingCorner: Edge.EncoreGlass::Corner.Style = .concentric, topTrailingCorner: Edge.EncoreGlass::Corner.Style = .concentric,
                bottomLeadingCorner: Edge.EncoreGlass::Corner.Style = .concentric, bottomTrailingCorner: Edge.EncoreGlass::Corner.Style = .concentric) {
        corners = .init(topLeading: topLeadingCorner, topTrailing: topTrailingCorner, bottomLeading: bottomLeadingCorner, bottomTrailing: bottomTrailingCorner)
    }
    public init(uniformTopCorners: Edge.EncoreGlass::Corner.Style = .concentric, uniformBottomCorners: Edge.EncoreGlass::Corner.Style = .concentric) {
        corners = .init(topLeading: uniformTopCorners, topTrailing: uniformTopCorners, bottomLeading: uniformBottomCorners, bottomTrailing: uniformBottomCorners)
    }
    public init(uniformLeadingCorners: Edge.EncoreGlass::Corner.Style = .concentric, uniformTrailingCorners: Edge.EncoreGlass::Corner.Style = .concentric) {
        corners = .init(topLeading: uniformLeadingCorners, topTrailing: uniformTrailingCorners, bottomLeading: uniformLeadingCorners, bottomTrailing: uniformTrailingCorners)
    }
    public init(uniformTopCorners: Edge.EncoreGlass::Corner.Style = .concentric, bottomLeadingCorner: Edge.EncoreGlass::Corner.Style = .concentric,
                bottomTrailingCorner: Edge.EncoreGlass::Corner.Style = .concentric) {
        corners = .init(topLeading: uniformTopCorners, topTrailing: uniformTopCorners, bottomLeading: bottomLeadingCorner, bottomTrailing: bottomTrailingCorner)
    }
    public init(uniformBottomCorners: Edge.EncoreGlass::Corner.Style = .concentric, topLeadingCorner: Edge.EncoreGlass::Corner.Style = .concentric,
                topTrailingCorner: Edge.EncoreGlass::Corner.Style = .concentric) {
        corners = .init(topLeading: topLeadingCorner, topTrailing: topTrailingCorner, bottomLeading: uniformBottomCorners, bottomTrailing: uniformBottomCorners)
    }
    public init(uniformLeadingCorners: Edge.EncoreGlass::Corner.Style = .concentric, topTrailingCorner: Edge.EncoreGlass::Corner.Style = .concentric,
                bottomTrailingCorner: Edge.EncoreGlass::Corner.Style = .concentric) {
        corners = .init(topLeading: uniformLeadingCorners, topTrailing: topTrailingCorner, bottomLeading: uniformLeadingCorners, bottomTrailing: bottomTrailingCorner)
    }
    public init(uniformTrailingCorners: Edge.EncoreGlass::Corner.Style = .concentric, topLeadingCorner: Edge.EncoreGlass::Corner.Style = .concentric,
                bottomLeadingCorner: Edge.EncoreGlass::Corner.Style = .concentric) {
        corners = .init(topLeading: topLeadingCorner, topTrailing: uniformTrailingCorners, bottomLeading: bottomLeadingCorner, bottomTrailing: uniformTrailingCorners)
    }
    nonisolated public func path(in rect: CGRect) -> Path {
        guard !rect.isEmpty, !rect.isInfinite else { return Path() }
        guard isUniform else { return corners.path(in: rect) }
        let limit = min(rect.width, rect.height) / 2
        let most = [corners.topLeading, corners.topTrailing, corners.bottomLeading, corners.bottomTrailing].map { $0.resolved(limit: limit) }.max() ?? 0
        return EncoreGlass::RoundedRectangularShapeCorners.fixed(most).path(in: rect)
    }
    public var animatableData: AnimatableData {
        get { AnimatableData(values: corners.animatableData) }
        set { corners.animatableData = newValue.values }
    }
    public struct AnimatableData: Equatable, VectorArithmetic, Sendable {
        var values: EncoreGlass::RoundedRectangularShapeCorners.AnimatableData
        public static var zero: AnimatableData { AnimatableData(values: .zero) }
        public static func + (a: AnimatableData, b: AnimatableData) -> AnimatableData { AnimatableData(values: a.values + b.values) }
        public static func - (a: AnimatableData, b: AnimatableData) -> AnimatableData { AnimatableData(values: a.values - b.values) }
        public mutating func scale(by rhs: Double) { values.scale(by: rhs) }
        public var magnitudeSquared: Double { values.magnitudeSquared }
    }
}

extension Shape where Self == EncoreGlass::ConcentricRectangle {
    public static func rect(corners: EncoreGlass::ConcentricRectangle.CornerStyle, isUniform: Bool = false) -> Self {
        Self(corners: corners, isUniform: isUniform)
    }
}

nonisolated public struct DebugReplaceableView: View {
    let view: AnyView
    @usableFromInline nonisolated internal init<V: View>(_erasing view: V) { self.view = AnyView(view) }
    public var body: Never { fatalError() }
    nonisolated public static func _makeView(view: _GraphValue<Self>, inputs: _ViewInputs) -> _ViewOutputs {
        AnyView._makeView(view: view[\.view], inputs: inputs)
    }
    nonisolated public static func _makeViewList(view: _GraphValue<Self>, inputs: _ViewListInputs) -> _ViewListOutputs {
        AnyView._makeViewList(view: view[\.view], inputs: inputs)
    }
    nonisolated public static func _viewListCount(inputs: _ViewListCountInputs) -> Int? { nil }
}
