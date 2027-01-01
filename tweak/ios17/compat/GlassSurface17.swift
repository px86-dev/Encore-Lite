import SwiftUI

// Join only the span shared by the facing edges. At the spacing limit
// the waist tapers to zero. Never flood the entire union of the two frames.
enum EncoreGlassJoin {
    // Connected components, not one bounding box for the whole toolbar.
    // Colour/style compatibility is supplied by the container.
    static func clusters(_ frames: [CGRect], spacing: CGFloat,
                         compatible: (Int, Int) -> Bool) -> [[Int]] {
        var visited = Set<Int>()
        var result = [[Int]]()
        for i in frames.indices where !visited.contains(i) && !frames[i].isEmpty {
            var group = [i]
            visited.insert(i)
            var cursor = 0
            while cursor < group.count {
                let j = group[cursor], a = frames[j]
                cursor += 1
                for k in frames.indices where !visited.contains(k) && !frames[k].isEmpty {
                    let b = frames[k]
                    let dx = max(a.minX,b.minX) - min(a.maxX,b.maxX)
                    let dy = max(a.minY,b.minY) - min(a.maxY,b.maxY)
                    guard (dx < 0 && dy < spacing) || (dy < 0 && dx < spacing),
                          compatible(j,k) else { continue }
                    group.append(k)
                    visited.insert(k)
                }
            }
            result.append(group.sorted())
        }
        return result
    }

    static func bridge(_ a: CGRect, _ b: CGRect, spacing: CGFloat) -> Path? {
        guard spacing.isFinite, spacing > 0, !a.isEmpty, !b.isEmpty, a.intersection(b).isEmpty else { return nil }
        let vertical = a.maxY <= b.minY || b.maxY <= a.minY
        func axis(_ r: CGRect) -> CGRect {
            vertical ? CGRect(x: r.minY, y: r.minX, width: r.height, height: r.width) : r
        }
        let left = axis(a), right = axis(b)
        let start = min(left.maxX, right.maxX), end = max(left.minX, right.minX)
        let top = max(left.minY, right.minY), bottom = min(left.maxY, right.maxY)
        let gap = end - start
        guard top < bottom, gap >= 0, gap < spacing else { return nil }
        let r = min((bottom - top) * 0.37, min(left.width, right.width) / 2) * sqrt(1 - gap / spacing)
        let y = (top + bottom) / 2
        let l = start - r * 0.55, u = end + r * 0.55
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            vertical ? CGPoint(x: y, y: x) : CGPoint(x: x, y: y)
        }
        return Path { path in
            path.move(to: p(l, y - r))
            path.addQuadCurve(to: p(u, y - r), control: p((l + u) / 2, y))
            path.addLine(to: p(u, y + r))
            path.addQuadCurve(to: p(l, y + r), control: p((l + u) / 2, y))
            path.closeSubpath()
        }
    }
}

// Geometry is expressed in the actual window's coordinates. A small split
// pane can be a page, and a very large menu can still be just a panel.
enum EncoreGlassBacking {
    static func extended(_ rect: CGRect, safe: CGRect, page: CGRect, pixel: CGFloat) -> CGRect {
        guard !rect.isEmpty, !safe.isEmpty, !page.isEmpty,
              !rect.isInfinite, !safe.isInfinite, !page.isInfinite,
              rect.intersects(safe), pixel.isFinite else { return rect }
        let tolerance = min(1, max(0, pixel))
        let x0 = rect.minX <= safe.minX + tolerance ? min(rect.minX, page.minX) : rect.minX
        let x1 = rect.maxX >= safe.maxX - tolerance ? max(rect.maxX, page.maxX) : rect.maxX
        let y0 = rect.minY <= safe.minY + tolerance ? min(rect.minY, page.minY) : rect.minY
        let y1 = rect.maxY >= safe.maxY - tolerance ? max(rect.maxY, page.maxY) : rect.maxY
        return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    static func page(_ frame: CGRect, size: CGSize, viewport: CGRect, pixel: CGFloat) -> Bool {
        // Translated or scaled pages may not receive another layout callback.
        covers(frame, viewport: viewport, pixel: pixel) ||
            covers(CGRect(origin: viewport.origin, size: size), viewport: viewport, pixel: pixel)
    }

    static func covers(_ rect: CGRect, viewport: CGRect, pixel: CGFloat) -> Bool {
        guard !rect.isEmpty, !viewport.isEmpty, !rect.isInfinite, !viewport.isInfinite,
              rect.minX.isFinite, rect.maxX.isFinite, rect.minY.isFinite, rect.maxY.isFinite,
              pixel.isFinite else { return false }
        let tolerance = min(1, max(0, pixel))
        return rect.insetBy(dx: -tolerance, dy: -tolerance).contains(viewport)
    }
}

#if canImport(UIKit)
import UIKit
@_silgen_name("encoreUsesGlass17")
func encoreUsesGlass17() -> Int32

private final class EncorePageFill17: UIView {
    var base: UIColor = .systemBackground
    func refresh() {
        // A page arriving in a window must not fade from a recycled button's
        // clear backing while its foreground animates into place.
        var color = base
        if let window, !bounds.isEmpty, !window.bounds.isEmpty {
            let safe = window.safeAreaLayoutGuide.layoutFrame
            let region = safe.isEmpty ? window.bounds : safe
            let frame = convert(bounds, to: window)
            if !EncoreGlassBacking.page(frame, size: bounds.size, viewport: region, pixel: 1 / window.screen.scale) {
                color = .clear
            }
        }
        guard backgroundColor != color else { return }
        UIView.performWithoutAnimation {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.removeAnimation(forKey: "backgroundColor")
            backgroundColor = color
            CATransaction.commit()
        }
    }
    override func didMoveToWindow() { super.didMoveToWindow(); refresh() }
    override func layoutSubviews() { super.layoutSubviews(); refresh() }
    override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); refresh() }
}
private struct EncorePageProbe17: UIViewRepresentable {
    let dark: Bool
    func makeUIView(context: Context) -> EncorePageFill17 {
        let view = EncorePageFill17()
        view.backgroundColor = .systemBackground
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        return view
    }
    func updateUIView(_ view: EncorePageFill17, context: Context) {
        view.base = UIColor(white: dark ? 0.16 : 0.96, alpha: 1)
        view.refresh()
        view.setNeedsLayout()
    }
}
#endif

// Keep the cover outside matched geometry and press animations. Its
// rectangle also fills the corners of the SDK's default capsule.
struct EncoreGlassBase<S: Shape>: View {
    let shape: S
    var container = false
    var viewport: CGRect? = nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque

    @Environment(\.displayScale) private var displayScale

    private var drawsPanelEdge: Bool {
        #if canImport(UIKit)
        return encoreUsesGlass17() != 0
        #else
        return true
        #endif
    }

    // A menu's backing stays opaque over document text. Paint a narrow
    // inside bevel below the page probe so a full-page cover has no seam.
    @ViewBuilder private var panelEdge: some View {
        let dark = scheme == .dark
        let high = contrast == .increased
        let edge = dark ? Color.white : Color.black
        if !opaque {
            shape.fill(LinearGradient(colors: [.white.opacity(dark ? 0.075 : 0.28),
                                                .clear, .black.opacity(dark ? 0.08 : 0.025)],
                                      startPoint: .top, endPoint: .bottom))
        }
        shape.stroke(LinearGradient(
            colors: [edge.opacity(high ? 0.85 : (dark ? 0.65 : 0.27)),
                     edge.opacity(high ? 0.52 : (dark ? 0.24 : 0.15)),
                     edge.opacity(high ? 0.68 : (dark ? 0.44 : 0.22))],
            startPoint: .topLeading, endPoint: .bottomTrailing),
            lineWidth: high ? 3 : max(1, 2 / max(1, displayScale))).clipShape(shape)
    }

    var body: some View {
        let base = Color(white: scheme == .dark ? 0.16 : 0.96)
        ZStack {
            if container {
                shape.fill(base)
                    .shadow(color: .black.opacity(0.18), radius: 9, y: 4)
                if drawsPanelEdge { panelEdge }
            }
            #if canImport(UIKit)
            EncorePageProbe17(dark: scheme == .dark).ignoresSafeArea()
            #else
            GeometryReader { area in
                if let viewport, EncoreGlassBacking.covers(CGRect(origin: .zero, size: area.size),
                                                          viewport: viewport, pixel: 1) {
                    base.ignoresSafeArea()
                }
            }
            #endif
        }
        .transition(.identity)
        .transaction { $0.animation = nil }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// The specular wash, inner crescent, caustic bounce and dual rim keep the
// contour legible over any backdrop. Only the decoration moves when pressed.
struct EncoreGlassSurface<S: Shape>: View {
    let shape: S
    let clear: Bool
    let tint: Color?
    let pressed: Bool
    let prominent: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    nonisolated init(shape: S, clear: Bool, tint: Color?, pressed: Bool = false, prominent: Bool = false) {
        self.shape = shape
        self.clear = clear
        self.tint = tint
        self.pressed = pressed
        self.prominent = prominent
    }

    @ViewBuilder var body: some View {
        #if canImport(UIKit)
        if encoreUsesGlass17() == 0 {
            // Preserve an explicit background on old clients without adopting
            // new chrome. Page privacy backing remains a separate layer.
            if prominent {
                shape.fill(.tint).allowsHitTesting(false)
            } else if opaque {
                shape.fill(Color(white: scheme == .dark ? 0.16 : 0.96)).allowsHitTesting(false)
            } else {
                shape.fill(.regularMaterial).allowsHitTesting(false)
            }
        } else {
            specular
        }
        #else
        specular
        #endif
    }

    @ViewBuilder private var specular: some View {
        let dark = scheme == .dark
        let high = contrast == .increased
        let base = Color(white: dark ? 0.16 : 0.96)
        let edge = dark ? Color.white : Color.black
        let material: Material = clear ? .ultraThin : .thin
        let glint = Color.white.opacity(pressed ? 0.96 : (dark ? 0.64 : 0.88))
        let caustic = Color.white.opacity(pressed ? 0.56 : (dark ? 0.28 : 0.48))
        let shade = edge.opacity(high ? 0.72 : (dark ? 0.24 : 0.20))
        ZStack {
            // Clip every fill layer — material, wash, tint, and specular gradient —
            // with .clipShape(shape) so custom shapes and LinearGradient fills on
            // iOS 17 never bleed into a square bounding box.
            ZStack {
                if opaque {
                    base
                } else {
                    Rectangle().fill(material)
                    base.opacity(clear ? 0.035 : (high ? 0.42 : 0.14))
                }
                if prominent {
                    Rectangle().fill(.tint.opacity(opaque ? 1 : 0.90))
                } else if let tint {
                    tint.opacity(clear ? 0.15 : 0.25)
                }
                // Overhead specular sheen tapering into a subtle bottom caustic bounce.
                if !opaque {
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(pressed ? 0.22 : (clear ? 0.06 : 0.10)), location: 0.0),
                            .init(color: .white.opacity(pressed ? 0.09 : (clear ? 0.01 : 0.035)), location: 0.23),
                            .init(color: .black.opacity(dark ? 0.10 : 0.04), location: 0.74),
                            .init(color: .white.opacity(pressed ? 0.22 : (dark ? 0.10 : 0.16)), location: 1.0),
                        ],
                        startPoint: .top, endPoint: .bottom)
                    GeometryReader { area in
                        let radius = max(1, area.size.width * 0.64)
                        RadialGradient(colors: [.white.opacity(pressed ? 0.30 : (clear ? 0.12 : 0.19)),
                                                .white.opacity(0)],
                                       center: UnitPoint(x: pressed && !reduceMotion ? 0.54 : 0.22, y: -0.14),
                                       startRadius: 0, endRadius: radius)
                    }
                }
            }
            .clipShape(shape)
            // Keep shadows off the material itself so it can sample the backdrop.
            shape.stroke(LinearGradient(
                stops: [.init(color: glint, location: 0), .init(color: shade, location: 0.23),
                        .init(color: edge.opacity(0.05), location: 0.55),
                        .init(color: caustic, location: 0.87), .init(color: glint, location: 1)],
                startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: high ? 3 : 1.7)
                .clipShape(shape)
                .shadow(color: .black.opacity(dark ? 0.34 : 0.18), radius: 2.5, y: 1)
            if !(high && !dark) {
                shape.stroke(
                    LinearGradient(
                        colors: [.white.opacity(pressed ? 0.65 : (dark ? 0.26 : 0.55)), .clear, caustic.opacity(0.65)],
                        startPoint: .top, endPoint: .bottom),
                    lineWidth: 1.5)
                    .clipShape(shape)
            }
        }
        .scaleEffect(pressed && !reduceMotion ? 1.035 : 1)
        .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.70), value: pressed)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// Per-edge scroll edge effect state (0 = none/automatic, 1 = hard, 2 = soft).
// Uses both EnvironmentValues (outer -> inner) and PreferenceKey (inner -> outer)
// so hiding works in either modifier order and chained styles never double-draw.
struct EncoreScrollEdgeConfig: Equatable {
    var top: UInt8 = 0
    var bottom: UInt8 = 0
    var leading: UInt8 = 0
    var trailing: UInt8 = 0
    var hidden: Edge.Set = []

    init() {}
    init(kind: UInt8, edges: Edge.Set) {
        if edges.contains(.top) { top = kind }
        if edges.contains(.bottom) { bottom = kind }
        if edges.contains(.leading) { leading = kind }
        if edges.contains(.trailing) { trailing = kind }
    }

    func active(_ edge: Edge) -> UInt8 {
        if hidden.contains(Edge.Set(edge)) { return 0 }
        switch edge {
        case .top: return top
        case .bottom: return bottom
        case .leading: return leading
        case .trailing: return trailing
        }
    }

    mutating func set(_ kind: UInt8, for edges: Edge.Set) {
        if edges.contains(.top) { top = kind }
        if edges.contains(.bottom) { bottom = kind }
        if edges.contains(.leading) { leading = kind }
        if edges.contains(.trailing) { trailing = kind }
    }
}

struct EncoreScrollEdgePref: Equatable {
    var hidden: Edge.Set = []
    var unhidden: Edge.Set = []
    var owned: Edge.Set = []
}

enum EncoreScrollEdgePrefKey: PreferenceKey {
    static let defaultValue = EncoreScrollEdgePref()
    static func reduce(value: inout EncoreScrollEdgePref, nextValue: () -> EncoreScrollEdgePref) {
        let next = nextValue()
        value.hidden.formUnion(next.hidden)
        value.unhidden.formUnion(next.unhidden)
        value.owned.formUnion(next.owned)
    }
}

enum EncoreScrollEdgeHiddenKey: EnvironmentKey {
    static let defaultValue: Edge.Set = []
}

extension EnvironmentValues {
    var encoreScrollEdgeHidden: Edge.Set {
        get { self[EncoreScrollEdgeHiddenKey.self] }
        set { self[EncoreScrollEdgeHiddenKey.self] = newValue }
    }
}

struct EncoreScrollEdgeOverlay: View {
    let config: EncoreScrollEdgeConfig
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque

    private func edgeBand(_ kind: UInt8, vertical: Bool, start: UnitPoint, end: UnitPoint) -> some View {
        let dark = scheme == .dark
        let high = contrast == .increased
        let base = Color(white: dark ? 0.08 : 0.98)
        let hairline = (dark ? Color.white : Color.black).opacity(high ? 0.45 : (dark ? 0.22 : 0.14))
        let fadeMask = LinearGradient(
            stops: [
                .init(color: .black, location: 0.0),
                .init(color: .black.opacity(0.55), location: 0.45),
                .init(color: .clear, location: 1.0),
            ],
            startPoint: start, endPoint: end)
        return Group {
            if kind == 2 {
                Group {
                    if opaque {
                        LinearGradient(
                            stops: [
                                .init(color: base.opacity(dark ? 0.86 : 0.90), location: 0.0),
                                .init(color: base.opacity(dark ? 0.36 : 0.40), location: 0.48),
                                .init(color: base.opacity(0.0), location: 1.0),
                            ],
                            startPoint: start, endPoint: end)
                    } else {
                        ZStack {
                            Rectangle().fill(.ultraThinMaterial)
                            LinearGradient(
                                colors: [base.opacity(dark ? 0.46 : 0.56), base.opacity(0.0)],
                                startPoint: start, endPoint: end)
                        }
                        .mask(fadeMask)
                    }
                }
                .frame(width: vertical ? nil : 16, height: vertical ? 24 : nil)
            } else if kind == 1 {
                let align: Alignment = start == .top ? .top : (start == .bottom ? .bottom : (start == .leading ? .leading : .trailing))
                ZStack(alignment: align) {
                    LinearGradient(colors: [base.opacity(opaque ? 0.72 : 0.45), .clear], startPoint: start, endPoint: end)
                        .frame(width: vertical ? nil : 5, height: vertical ? 5 : nil)
                    Rectangle().fill(hairline)
                        .frame(width: vertical ? nil : (high ? 1 : 0.5), height: vertical ? (high ? 1 : 0.5) : nil)
                }
            }
        }
    }

    var body: some View {
        let topKind = config.active(.top)
        let bottomKind = config.active(.bottom)
        let leadingKind = config.active(.leading)
        let trailingKind = config.active(.trailing)
        ZStack {
            if topKind != 0 {
                VStack(spacing: 0) {
                    edgeBand(topKind, vertical: true, start: .top, end: .bottom)
                    Spacer(minLength: 0)
                }
            }
            if bottomKind != 0 {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    edgeBand(bottomKind, vertical: true, start: .bottom, end: .top)
                }
            }
            if leadingKind != 0 {
                HStack(spacing: 0) {
                    edgeBand(leadingKind, vertical: false, start: .leading, end: .trailing)
                    Spacer(minLength: 0)
                }
            }
            if trailingKind != 0 {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    edgeBand(trailingKind, vertical: false, start: .trailing, end: .leading)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct EncoreScrollEdgeStyleModifier: ViewModifier {
    let kind: UInt8
    let edges: Edge.Set
    @Environment(\.encoreScrollEdgeHidden) private var envHidden

    nonisolated init(kind: UInt8, edges: Edge.Set) {
        self.kind = kind
        self.edges = edges
    }

    func body(content: Content) -> some View {
        content
            .overlayPreferenceValue(EncoreScrollEdgePrefKey.self) { pref in
                let suppressed = envHidden.union(pref.hidden).subtracting(pref.unhidden)
                let drawEdges = edges.subtracting(suppressed).subtracting(pref.owned)
                if kind != 0 && !drawEdges.isEmpty {
                    EncoreScrollEdgeOverlay(config: EncoreScrollEdgeConfig(kind: kind, edges: drawEdges))
                }
            }
            .transformPreference(EncoreScrollEdgePrefKey.self) { value in
                if kind != 0 { value.owned.formUnion(edges) }
            }
    }
}

struct EncoreScrollEdgeHideModifier: ViewModifier {
    let hidden: Bool
    let edges: Edge.Set
    @Environment(\.encoreScrollEdgeHidden) private var envHidden

    nonisolated init(hidden: Bool, edges: Edge.Set) {
        self.hidden = hidden
        self.edges = edges
    }

    func body(content: Content) -> some View {
        var nextHidden = envHidden
        if hidden {
            nextHidden.formUnion(edges)
        } else {
            nextHidden.subtract(edges)
        }
        return content
            .environment(\.encoreScrollEdgeHidden, nextHidden)
            .transformPreference(EncoreScrollEdgePrefKey.self) { value in
                if hidden {
                    value.hidden.formUnion(edges)
                    value.unhidden.subtract(edges)
                } else {
                    value.hidden.subtract(edges)
                    value.unhidden.formUnion(edges)
                }
            }
    }
}

// Use one row/column before erasing content or applying a background.
// A TupleView passed straight to an inset otherwise has no layout policy.
struct EncoreBarItems: _VariadicView_UnaryViewRoot {
    var vertical = false
    var gap: CGFloat = 10
    func body(children: _VariadicView.Children) -> some View {
        if children.count <= 1 {
            ForEach(children) { $0 }
        } else if vertical {
            VStack(spacing: gap) { ForEach(children) { $0 } }
        } else {
            HStack(spacing: gap) { ForEach(children) { $0 } }
        }
    }
}

// EmptyView is removed by the toolbar builder. A clear, fixed-size view
// retains a real gap without adding a button or an accessibility target.
struct EncoreToolbarGap: View {
    let fixed: Bool
    var body: some View {
        Group {
            if fixed {
                Color.clear.frame(width: 10, height: 1).fixedSize()
            } else {
                Spacer(minLength: 8)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
