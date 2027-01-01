import SwiftUI

// More of iOS 17's visual effects (Subview.swift has the protocol; ScrollTransitions.swift uses them too).
extension VisualEffect {
    @_silgen_name("$s7SwiftUI12VisualEffectPAAE08rotationD0_6anchorQrAA5AngleV_AA9UnitPointVtF")
    public func encoreRotation(_ angle: Angle, anchor: UnitPoint) -> some VisualEffect {
        var result = parameters
        result.angle += angle
        result.anchor = anchor
        return result
    }
    @_silgen_name("$s7SwiftUI12VisualEffectPAAE09transformD0yQrSo17CGAffineTransformVF")
    public func encoreTransform(_ transform: CGAffineTransform) -> some VisualEffect {
        var result = parameters
        result.transform = result.transform.concatenating(transform)
        return result
    }
    @_silgen_name("$s7SwiftUI12VisualEffectPAAE4blur6radius6opaqueQr12CoreGraphics7CGFloatV_SbtF")
    public func encoreBlur(radius: CGFloat, opaque: Bool) -> some VisualEffect {
        var result = parameters
        result.blur += radius
        return result
    }
}

public struct LiftHoverEffect: CustomHoverEffect { public init() {} }
extension CustomHoverEffect where Self == LiftHoverEffect {
    public static var lift: Self { Self() }
}
extension VisualEffect {
    private func changed(_ change: (inout EffectParameters) -> Void) -> EffectParameters {
        var result = parameters
        change(&result)
        return result
    }
    public func brightness(_ amount: Double) -> some VisualEffect { changed { $0.brightness += amount } }
    public func contrast(_ amount: Double) -> some VisualEffect { changed { $0.contrast *= amount } }
    public func grayscale(_ amount: Double) -> some VisualEffect { changed { $0.grayscale = max($0.grayscale, amount) } }
    public func saturation(_ amount: Double) -> some VisualEffect { changed { $0.saturation *= amount } }
    public func hueRotation(_ angle: Angle) -> some VisualEffect { changed { $0.hue += angle } }
    public func blendMode(_ blendMode: BlendMode) -> some VisualEffect { changed { $0.blend = blendMode } }
    public func scaleEffect(_ scale: CGSize, anchor: UnitPoint = .center) -> some VisualEffect {
        changed { $0.sx *= scale.width; $0.sy *= scale.height; $0.anchor = anchor }
    }
    public func offset(_ offset: CGSize) -> some VisualEffect { encoreTransform(CGAffineTransform(translationX: offset.width, y: offset.height)) }
    public func rotation3DEffect(_ angle: Angle, axis: (x: CGFloat, y: CGFloat, z: CGFloat), anchor: UnitPoint = .center,
                                 anchorZ: CGFloat = 0, perspective: CGFloat = 1) -> some VisualEffect {
        changed { result in
            let turn = EffectTurn(angle: angle, x: axis.x, y: axis.y, z: axis.z, anchor: anchor, anchorZ: anchorZ, perspective: perspective)
            guard let first = result.turn, first.angle != .zero else { result.turn = turn; return }
            if first.x == turn.x, first.y == turn.y, first.z == turn.z, first.anchor == turn.anchor { result.turn!.angle += angle } else { result.turn2 = turn }
        }
    }
    @available(iOS 17.0, *)
    public func colorEffect(_ shader: SwiftUI.Shader, isEnabled: Bool = true) -> some VisualEffect {
        changed { $0.shaders.append(EffectShader(shader, .zero, isEnabled) { AnyView($0.colorEffect(shader, isEnabled: isEnabled)) }) }
    }
    @available(iOS 17.0, *)
    public func distortionEffect(_ shader: SwiftUI.Shader, maxSampleOffset: CGSize, isEnabled: Bool = true) -> some VisualEffect {
        changed { $0.shaders.append(EffectShader(shader, maxSampleOffset, isEnabled) { AnyView($0.distortionEffect(shader, maxSampleOffset: maxSampleOffset, isEnabled: isEnabled)) }) }
    }
    @available(iOS 17.0, *)
    public func layerEffect(_ shader: SwiftUI.Shader, maxSampleOffset: CGSize, isEnabled: Bool = true) -> some VisualEffect {
        changed { $0.shaders.append(EffectShader(shader, maxSampleOffset, isEnabled) { AnyView($0.layerEffect(shader, maxSampleOffset: maxSampleOffset, isEnabled: isEnabled)) }) }
    }
    public func transformEffect(_ transform: ProjectionTransform) -> some VisualEffect {
        encoreTransform(CGAffineTransform(a: transform.m11, b: transform.m12, c: transform.m21, d: transform.m22, tx: transform.m31, ty: transform.m32))
    }
}

/// A turn in space.
struct EffectTurn: Equatable { var angle: Angle, x: CGFloat, y: CGFloat, z: CGFloat, anchor: UnitPoint, anchorZ: CGFloat, perspective: CGFloat }
/// A shader in an effect. Its type is newer than this library's own code may name without a check of the system's version.
struct EffectShader: Equatable {
    let shader: Any, same: (Any) -> Bool, reach: CGSize, isEnabled: Bool, on: (AnyView) -> AnyView
    init<S: Equatable>(_ shader: S, _ reach: CGSize, _ isEnabled: Bool, on: @escaping (AnyView) -> AnyView) {
        (self.shader, self.reach, self.isEnabled, self.on) = (shader, reach, isEnabled, on)
        same = { $0 as? S == shader }
    }
    static func == (a: Self, b: Self) -> Bool { a.reach == b.reach && a.isEnabled == b.isEnabled && a.same(b.shader) }
}
extension EffectParameters {
    /// Without what is no number, as from a division by a size that is not known yet. Newer systems do without it; iOS 16's layers
    /// raise an exception, and since such a value is never equal to itself the effect would count as changed forever.
    var finite: Self {
        func number(_ value: Double, _ neutral: Double) -> Double { value.isFinite ? value : neutral }
        func number(_ value: CGFloat, _ neutral: CGFloat) -> CGFloat { value.isFinite ? value : neutral }
        func number(_ angle: Angle) -> Angle { angle.radians.isFinite ? angle : .zero }
        func number(_ turn: EffectTurn?) -> EffectTurn? {
            guard let turn, turn.angle.radians.isFinite, turn.x.isFinite, turn.y.isFinite, turn.z.isFinite, turn.anchorZ.isFinite, turn.perspective.isFinite else { return nil }
            return turn
        }
        var result = self
        (result.opacity, result.x, result.y) = (number(opacity, 1), number(x, 0), number(y, 0))
        (result.sx, result.sy, result.blur) = (number(sx, 1), number(sy, 1), number(blur, 0))
        (result.angle, result.hue, result.turn, result.turn2) = (number(angle), number(hue), number(turn), number(turn2))
        if !anchor.x.isFinite || !anchor.y.isFinite { result.anchor = .center }
        let t = transform
        if ![t.a, t.b, t.c, t.d, t.tx, t.ty].allSatisfy(\.isFinite) { result.transform = .identity }
        (result.brightness, result.contrast) = (number(brightness, 0), number(contrast, 1))
        (result.grayscale, result.saturation) = (number(grayscale, 0), number(saturation, 1))
        return result
    }
    /// `amount` of the way from these to the others, as an animation between the two effects would show them.
    func mixed(with other: Self, _ amount: Double) -> Self {
        if amount >= 1 { return other }
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * amount }
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * amount }
        func mix(_ a: Angle, _ b: Angle) -> Angle { .radians(mix(a.radians, b.radians)) }
        func mix(_ a: EffectTurn?, _ b: EffectTurn?) -> EffectTurn? {
            guard var turn = b ?? a else { return nil }
            turn.angle = mix(a?.angle ?? .zero, b?.angle ?? .zero)
            turn.perspective = mix(a?.perspective ?? turn.perspective, b?.perspective ?? turn.perspective)
            return turn
        }
        var result = other
        result.opacity = mix(opacity, other.opacity)
        (result.x, result.y, result.sx, result.sy) = (mix(x, other.x), mix(y, other.y), mix(sx, other.sx), mix(sy, other.sy))
        (result.angle, result.hue, result.blur) = (mix(angle, other.angle), mix(hue, other.hue), mix(blur, other.blur))
        let (a, b) = (transform, other.transform)
        result.transform = CGAffineTransform(a: mix(a.a, b.a), b: mix(a.b, b.b), c: mix(a.c, b.c), d: mix(a.d, b.d), tx: mix(a.tx, b.tx), ty: mix(a.ty, b.ty))
        (result.brightness, result.contrast) = (mix(brightness, other.brightness), mix(contrast, other.contrast))
        (result.grayscale, result.saturation) = (mix(grayscale, other.grayscale), mix(saturation, other.saturation))
        (result.turn, result.turn2) = (mix(turn, other.turn), mix(turn2, other.turn2))
        return result
    }
}
private struct EffectTurns: ViewModifier {
    let turn: EffectTurn?
    func body(content: Content) -> some View {
        let t = turn ?? EffectTurn(angle: .zero, x: 0, y: 1, z: 0, anchor: .center, anchorZ: 0, perspective: 1)
        content.rotation3DEffect(t.angle, axis: (t.x, t.y, t.z), anchor: t.anchor, anchorZ: t.anchorZ, perspective: t.perspective)
    }
}
private struct EffectShaders: ViewModifier {
    let list: [EffectShader]
    func body(content: Content) -> some View {
        if list.isEmpty { content } else { list.reduce(AnyView(content)) { $1.on($0) } }
    }
}
/// A view with an effect on it.
struct EffectOutput: ViewModifier {
    let p: EffectParameters
    init(p: EffectParameters) { self.p = p.finite }
    func body(content: Content) -> some View {
        content.modifier(EffectShaders(list: p.shaders)).blur(radius: p.blur).opacity(p.opacity).scaleEffect(x: p.sx, y: p.sy, anchor: p.anchor)
            .rotationEffect(p.angle, anchor: p.anchor).modifier(EffectTurns(turn: p.turn)).modifier(EffectTurns(turn: p.turn2)).transformEffect(p.transform)
            .modifier(EffectColors(p: p)).offset(x: p.x, y: p.y)
    }
}

public struct HighlightHoverEffect: CustomHoverEffect, Sendable { public init() {} }
extension CustomHoverEffect where Self == HighlightHoverEffect {
    public static var highlight: Self { Self() }
}

extension MatchedTransitionSourceConfiguration {
    public func background<S: ShapeStyle>(_ style: S) -> some MatchedTransitionSourceConfiguration { encoreChanging { $0.fill = AnyShapeStyle(style) } }
    public func clipShape<S: Shape>(_ shape: S) -> some MatchedTransitionSourceConfiguration {
#if !ENCORE_IOS15
        encoreChanging { $0.mask = AnyShape(shape) }
#else
        self
#endif
    }
    public func shadow(color: Color = Color(.sRGBLinear, white: 0, opacity: 0.33), radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0)
        -> some MatchedTransitionSourceConfiguration {
        encoreChanging {
            $0.shade = color
            $0.radius = max(0, radius)
            $0.x = x
            $0.y = y
        }
    }
    @_silgen_name("$s7SwiftUI36MatchedTransitionSourceConfigurationPAAE10backgroundyQrAA5ColorVF")
    public func encoreBackground(_ color: Color) -> some MatchedTransitionSourceConfiguration { encoreChanging { $0.fill = AnyShapeStyle(color) } }
}

// Apps have the exact type of this result compiled in (it is inlinable in Apple's interface), so it must be this one.
// iOS 16 does not read the value: it has one spacing between the sections of a list.
extension View {
    @_silgen_name("$s7SwiftUI4ViewPAAE18listSectionSpacingyQrAA04ListeF0VF")
    public func listSectionSpacing(_ spacing: ListSectionSpacing) -> some View {
        modifier(_TraitWritingModifier<EncoreViews::ListSectionSpacingTraitKey>(value: spacing)).environment(\.listSectionSpacing, spacing)
    }
    @_silgen_name("$s7SwiftUI4ViewPAAE18listSectionSpacingyQr12CoreGraphics7CGFloatVF")
    public func encoreListSectionSpacing(_ spacing: CGFloat) -> some View {
        modifier(_TraitWritingModifier<EncoreViews::ListSectionSpacingTraitKey>(value: .custom(spacing)))
            .environment(\.listSectionSpacing, .custom(spacing))
    }
    public func badgeProminence(_ prominence: BadgeProminence) -> some View { environment(\.encoreBadgeProminence, prominence) }
    public func layoutDirectionBehavior(_ behavior: LayoutDirectionBehavior) -> some View { modifier(_LayoutDirectionBehaviorEffect(behavior: behavior)) }
}
