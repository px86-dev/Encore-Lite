// iOS 17 view rendering honors animated points, cubic handles and the
// chosen color space. A ShapeStyle without bounds keeps the directional
// gradient approximation instead of repeating a fixed-size texture.
import SwiftUI
import UIKit

@available(iOS 17.0, *)
public struct MeshGradient: ShapeStyle, Equatable, @unchecked Sendable {
    @frozen public struct BezierPoint: Equatable, Sendable {
        public var position: SIMD2<Float>
        public var leadingControlPoint: SIMD2<Float>
        public var topControlPoint: SIMD2<Float>
        public var trailingControlPoint: SIMD2<Float>
        public var bottomControlPoint: SIMD2<Float>
        init(_ point: SIMD2<Float>) { position = point; leadingControlPoint = point; topControlPoint = point; trailingControlPoint = point; bottomControlPoint = point }
    }
    public enum Locations: Equatable, Sendable { case points([SIMD2<Float>]), bezierPoints([EncoreSwiftUIMissing::MeshGradient.BezierPoint]) }
    public enum Colors: Equatable, Sendable { case colors([Color]), resolvedColors([Color.EncoreSwiftUIMissing::Resolved]) }
    public var width: Int
    public var height: Int
    public var locations: EncoreSwiftUIMissing::MeshGradient.Locations
    public var colors: EncoreSwiftUIMissing::MeshGradient.Colors
    public var background: Color
    public var smoothsColors: Bool
    public var colorSpace: Gradient.ColorSpace
    public init(width: Int, height: Int, locations: EncoreSwiftUIMissing::MeshGradient.Locations, colors: EncoreSwiftUIMissing::MeshGradient.Colors, background: Color = .clear, smoothsColors: Bool = true,
                colorSpace: Gradient.ColorSpace = .device) {
        self.width = width
        self.height = height
        self.locations = locations
        self.colors = colors
        self.background = background
        self.smoothsColors = smoothsColors
        self.colorSpace = colorSpace
    }
    public static func == (a: Self, b: Self) -> Bool {
        a.width == b.width && a.height == b.height && a.locations == b.locations && a.colors == b.colors && a.background == b.background && a.smoothsColors == b.smoothsColors && a.colorSpace == b.colorSpace
    }

    fileprivate var points: [SIMD2<Float>] {
        switch locations { case .points(let points): return points; case .bezierPoints(let points): return points.map(\.position) }
    }
    fileprivate var handles: [SIMD2<Float>] {
        guard case .bezierPoints(let vertices) = locations else { return [] }
        return vertices.flatMap { point in
            [point.leadingControlPoint, point.topControlPoint, point.trailingControlPoint, point.bottomControlPoint]
        }
    }
    fileprivate func rgba(_ dark: Bool) -> [SIMD4<Float>] {
        switch colors {
        case .colors(let colors): return colors.map { encoreRGBA($0, dark) }
        case .resolvedColors(let colors): return colors.map { SIMD4($0.red, $0.green, $0.blue, $0.opacity) }
        }
    }

    /// Top to bottom or side to side, whichever differs more, resolving light/dark colors dynamically.
    private var straight: LinearGradient {
        let light = rgba(false), dark = rgba(true)
        guard width > 0, height > 0, width <= light.count / height, width <= dark.count / height else {
            return LinearGradient(colors: [background], startPoint: .top, endPoint: .bottom)
        }
        func mean(_ source: [SIMD4<Float>], _ picked: [Int]) -> SIMD4<Float> {
            picked.map { source[$0] }.reduce(SIMD4(repeating: 0), +) / Float(picked.count)
        }
        let rowsL = (0..<height).map { y in mean(light, (0..<width).map { y * width + $0 }) }
        let colsL = (0..<width).map { x in mean(light, (0..<height).map { $0 * width + x }) }
        func spread(_ line: [SIMD4<Float>]) -> Float { zip(line, line.dropFirst()).map { let d = $0 - $1; return (d * d).sum() }.reduce(0, +) }
        let down = spread(rowsL) >= spread(colsL)
        let lineL = down ? rowsL : colsL
        let lineD = down
            ? (0..<height).map { y in mean(dark, (0..<width).map { y * width + $0 }) }
            : (0..<width).map { x in mean(dark, (0..<height).map { $0 * width + x }) }
        let colors = zip(lineL, lineD).map { l, d in
            Color(uiColor: UIColor { traits in
                let c = traits.userInterfaceStyle == .dark ? d : l
                return UIColor(red: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: CGFloat(c.w))
            })
        }
        return LinearGradient(colors: colors, startPoint: down ? .top : .leading, endPoint: down ? .bottom : .trailing)
    }
    public func _apply(to shape: inout _ShapeStyle_Shape) { AnyShapeStyle(straight)._apply(to: &shape) }
    public static func _apply(to type: inout _ShapeStyle_ShapeType) { AnyShapeStyle._apply(to: &type) }
}

private func encoreRGBA(_ color: Color, _ dark: Bool) -> SIMD4<Float> {
    var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
    UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light)).getRed(&r, green: &g, blue: &b, alpha: &a)
    return SIMD4(Float(r), Float(g), Float(b), Float(a))
}

@available(iOS 17.0, *)
extension EncoreSwiftUIMissing::MeshGradient: View {
    public var body: some View { EncoreMeshView(mesh: self) }
}
@available(iOS 17.0, *)
private struct EncoreMeshView: View {
    let mesh: EncoreSwiftUIMissing::MeshGradient
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let dark = scheme == .dark
        EncoreMeshPicture(width: mesh.width, height: mesh.height, smooth: mesh.smoothsColors,
                          perceptual: mesh.colorSpace == .perceptual,
                          back: encoreRGBA(mesh.background, dark), points: mesh.points,
                          handles: mesh.handles, colors: mesh.rgba(dark))
    }
}
/// Points and colors as one list of numbers, so that a change to them can be animated.
private struct EncoreNumbers: VectorArithmetic {
    var values: [Float] = []
    static var zero: Self { Self() }
    private static func both(_ a: Self, _ b: Self, _ f: (Float, Float) -> Float) -> Self {
        if a.values.isEmpty { return Self(values: b.values.map { f(0, $0) }) }
        if b.values.isEmpty { return Self(values: a.values.map { f($0, 0) }) }
        return a.values.count == b.values.count ? Self(values: zip(a.values, b.values).map(f)) : b
    }
    static func + (a: Self, b: Self) -> Self { both(a, b, +) }
    static func - (a: Self, b: Self) -> Self { both(a, b, -) }
    mutating func scale(by factor: Double) { for i in values.indices { values[i] *= Float(factor) } }
    var magnitudeSquared: Double { values.reduce(0) { $0 + Double($1 * $1) } }
}
private struct EncoreMeshPicture: View, Animatable {
    let width: Int, height: Int, smooth: Bool, perceptual: Bool
    var back: SIMD4<Float>
    var points: [SIMD2<Float>], handles: [SIMD2<Float>], colors: [SIMD4<Float>]
    @Environment(\.displayScale) private var scale
    var animatableData: EncoreNumbers {
        get {
            var values = [back.x, back.y, back.z, back.w]
            for p in points { values.append(p.x); values.append(p.y) }
            for p in handles { values.append(p.x); values.append(p.y) }
            for c in colors { values.append(contentsOf: [c.x, c.y, c.z, c.w]) }
            return EncoreNumbers(values: values)
        }
        set {
            let v = newValue.values
            guard v.count == 4 + (points.count + handles.count)*2 + colors.count*4 else { return }
            back = SIMD4(v[0], v[1], v[2], v[3])
            var offset = 4
            for i in points.indices { points[i] = SIMD2(v[offset], v[offset+1]); offset += 2 }
            for i in handles.indices { handles[i] = SIMD2(v[offset], v[offset+1]); offset += 2 }
            for i in colors.indices {
                colors[i] = SIMD4(v[offset], v[offset+1], v[offset+2], v[offset+3])
                offset += 4
            }
        }
    }
    var body: some View {
        Rectangle().fill(.clear).overlay {
            GeometryReader { proxy in
                if let image = paint(proxy.size) {
                    Image(decorative: image, scale: 1).resizable().interpolation(.high)
                } else {
                    Color(.sRGB, red: Double(back.x), green: Double(back.y), blue: Double(back.z), opacity: Double(back.w))
                }
            }
        }.clipped()
    }

    private func paint(_ size: CGSize) -> CGImage? {
        guard let (w,h) = EncoreMeshMath17.rasterSize(width: Double(size.width), height: Double(size.height), scale: Double(scale)),
              let bytes = EncoreMeshMath17.render(width: width, height: height, points: points, handles: handles,
                                                  colors: colors, background: back, smooth: smooth, perceptual: perceptual,
                                                  rasterWidth: w, rasterHeight: h),
              let data = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let bitmap = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w*4,
                       space: space, bitmapInfo: bitmap, provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
