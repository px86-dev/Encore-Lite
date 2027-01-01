// SwiftUI of iOS 18 that apps count on and iOS 17.0 lacks. Module SwiftUI (module-abi-name).
import SwiftUI
import Foundation

extension View {
    // New names of iOS 16's toolbar(_:for:) and toolbarBackground(_:for:). A list cannot be handed on to a variadic function; the
    // number of bars in a call never changes, so the view keeps its identity.
    @ViewBuilder nonisolated public func toolbarVisibility(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View {
        switch bars.count {
        case 0: self
        case 1: toolbar(visibility, for: bars[0])
        case 2: toolbar(visibility, for: bars[0], bars[1])
        case 3: toolbar(visibility, for: bars[0], bars[1], bars[2])
        default: toolbar(visibility, for: bars[0], bars[1], bars[2], bars[3])
        }
    }
    @ViewBuilder nonisolated public func toolbarBackgroundVisibility(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View {
        switch bars.count {
        case 0: self
        case 1: toolbarBackground(visibility, for: bars[0])
        case 2: toolbarBackground(visibility, for: bars[0], bars[1])
        case 3: toolbarBackground(visibility, for: bars[0], bars[1], bars[2])
        default: toolbarBackground(visibility, for: bars[0], bars[1], bars[2], bars[3])
        }
    }
    // iOS 17 cannot make a label out of the one a view has: the view keeps its own.
    nonisolated public func accessibilityLabel<V: View>(@ViewBuilder content: (_ label: PlaceholderContentView<Self>) -> V) -> some View { self }
}

extension ToolbarDefaultItemKind {
    // iOS 17 cannot take the title away. On an iPhone there is no sidebar button, so asking for that instead changes nothing.
    public static var title: ToolbarDefaultItemKind { .sidebarToggle }
}

extension ContainerBackgroundPlacement {
    // iOS 17 has no place behind all columns; that of the navigation is the nearest.
    public static var navigationSplitView: ContainerBackgroundPlacement { .navigation }
}

extension ViewAlignedScrollTargetBehavior.LimitBehavior {
    public static var alwaysByOne: ViewAlignedScrollTargetBehavior.LimitBehavior { .always }
    public static var alwaysByFew: ViewAlignedScrollTargetBehavior.LimitBehavior { .always }
}

// SwiftUI 17 compiles a native shader when it draws its first sample.
// Request that first draw offscreen, in the usage mode the caller requested.
// ImageRenderer does not expose the Metal pipeline or its compilation log.
extension Shader {
    public struct UsageType: Hashable, Sendable {
        fileprivate enum Kind: Hashable, Sendable { case fill, color, distortion, layer }
        fileprivate let kind: Kind
        public static let shapeStyle = Self(kind: .fill), colorEffect = Self(kind: .color)
        public static let distortionEffect = Self(kind: .distortion), layerEffect = Self(kind: .layer)
    }

    public func compile(as type: Shader.EncoreMore17::UsageType) async throws {
        try Task.checkCancellation()
        try await MainActor.run {
            let sample: AnyView
            switch type.kind {
            case .fill: sample = AnyView(Rectangle().fill(self))
            case .color: sample = AnyView(Color.white.colorEffect(self))
            case .distortion: sample = AnyView(Color.white.distortionEffect(self, maxSampleOffset: .zero))
            case .layer: sample = AnyView(Color.white.layerEffect(self, maxSampleOffset: .zero))
            }
            let renderer = ImageRenderer(content: sample.frame(width: 2, height: 2))
            guard renderer.cgImage != nil else { throw CocoaError(.featureUnsupported) }
        }
        try Task.checkCancellation()
    }
}

extension LocalizedStringKey.StringInterpolation {
    public mutating func appendInterpolation<V, F: DiscreteFormatStyle>(_ source: TimeDataSource<V>, format: F) where V == F.FormatInput, F.FormatOutput == AttributedString {
        appendInterpolation(Text(source, format: format))
    }
}

extension Spring {
    // iOS 17.0-17.3's SwiftUI.Spring.update overwrites `value` with the relative displacement instead of
    // adding it to the starting `value`, so any spring starting away from zero never settles to `target`.
    public func encoreUpdate<V: VectorArithmetic>(value: inout V, velocity: inout V, target: V, deltaTime: Double) {
        let delta = target - value
        let nextVelocity = self.velocity(target: delta, initialVelocity: velocity, time: deltaTime)
        value += self.value(target: delta, initialVelocity: velocity, time: deltaTime)
        velocity = nextVelocity
    }
}
