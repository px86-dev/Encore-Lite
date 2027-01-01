// Native scrollPosition remains the source for a single ID and the fallback
// when a container does not expose its targets. See watchLayoutTargets below.
import SwiftUI

private struct Follow<ID: Hashable>: ViewModifier {
    let anchor: UnitPoint?
    let report: (AnyHashable?) -> Void
    @State private var id: ID?
    func body(content: Content) -> some View {
        content.scrollPosition(id: $id, anchor: anchor).onChange(of: id) { _, id in report(id.map { AnyHashable($0) }) }
    }
}

@MainActor private func follow<ID: Hashable>(_ content: AnyView, _ type: ID.Type, _ anchor: UnitPoint?, _ report: @escaping (AnyHashable?) -> Void) -> AnyView {
    AnyView(content.modifier(Follow<ID>(anchor: anchor, report: report)))
}

@_silgen_name("encore_follow_targets")
@MainActor public func followTargets(_ content: AnyView, _ type: any Hashable.Type, _ anchor: UnitPoint?, _ report: @escaping (AnyHashable, Bool) -> Void) -> AnyView {
    follow(content, type, anchor) { if let id = $0 { report(id, true) } }
}

@_silgen_name("encore_watch_targets")
@MainActor public func watchTargets(_ content: AnyView, _ type: any Hashable.Type, _ threshold: Double, _ report: @escaping ([AnyHashable]) -> Void) -> AnyView {
    follow(content, type, nil) { report($0.map { [$0] } ?? []) }
}

// SwiftUI 17 does not offer a public list of visible scroll targets. Preserve
// the native target layout, lazy container, scroll position and snapping.
// Attach bounds preferences only to identifiable children in that layout.
private struct TargetBounds17<ID: Hashable>: PreferenceKey {
    struct Entry {
        let id: ID
        let bounds: Anchor<CGRect>
    }
    static var defaultValue: [Entry] { [] }
    static func reduce(value: inout [Entry], nextValue: () -> [Entry]) {
        value.append(contentsOf: nextValue())
    }
}

private struct AnchoredRows17<ID: Hashable>: _VariadicView_MultiViewRoot {
    let range: Range<Int>?
    func body(children: _VariadicView.Children) -> some View {
        ForEach(children) { child in
            if let id = child.id(as: ID.self) ?? rangeID(child.id) {
                child.anchorPreference(key: TargetBounds17<ID>.self, value: .bounds) {
                    [TargetBounds17<ID>.Entry(id: id, bounds: $0)]
                }.id(id)
            } else {
                child
            }
        }
    }
    private func rangeID(_ id: AnyHashable) -> ID? {
        guard ID.self == Int.self, let range else { return nil }
        let parts = Mirror(reflecting: id.base)
        let raw = parts.descendant("explicitID") ?? id.base
        guard let index = Mirror(reflecting: raw).descendant("first") as? Int,
              index >= 0, index < range.count else { return nil }
        return (range.lowerBound + index) as? ID
    }
}

@MainActor private protocol VisibleRows17 {
    func observed<ID: Hashable>(_ type: ID.Type) -> AnyView?
}
@MainActor private protocol VisibleScroll17 {
    func observedScroll<ID: Hashable>(_ type: ID.Type) -> AnyView?
}

extension ModifiedContent: VisibleRows17, VisibleScroll17 where Content: View, Modifier: ViewModifier {
    fileprivate func observed<ID: Hashable>(_ type: ID.Type) -> AnyView? {
        guard let rows = (content as? any VisibleRows17)?.observed(type) else { return nil }
        return AnyView(rows.modifier(modifier))
    }
    fileprivate func observedScroll<ID: Hashable>(_ type: ID.Type) -> AnyView? {
        guard let scroll = (content as? any VisibleScroll17)?.observedScroll(type) else { return nil }
        return AnyView(scroll.modifier(modifier))
    }
}

extension ScrollView: VisibleScroll17 {
    fileprivate func observedScroll<ID: Hashable>(_ type: ID.Type) -> AnyView? {
        guard let rows = (content as? any VisibleRows17)?.observed(type) else { return nil }
        return AnyView(ScrollView<AnyView>(axes, showsIndicators: showsIndicators) { rows })
    }
}

// Only use the known, typed storage of a stack. Unknown layouts keep the
// native scrollPosition path instead of synthesizing IDs from row numbers.
private struct RowStorage17<Rows: View, Alignment> {
    let rows: Rows
    let alignment: Alignment
    let spacing: CGFloat?
    let pinned: PinnedScrollableViews
    init?(_ stack: Any) {
        let mirror = Mirror(reflecting: stack)
        let tree = mirror.descendant("_tree") ?? stack
        let layout = Mirror(reflecting: tree).descendant("root") ?? tree
        let properties = Mirror(reflecting: layout)
        guard let rows = Mirror(reflecting: tree).descendant("content") as? Rows,
              let alignment = properties.descendant("alignment") as? Alignment,
              let spacing = properties.descendant("spacing") as? CGFloat? else { return nil }
        self.rows = rows
        self.alignment = alignment
        self.spacing = spacing
        self.pinned = properties.descendant("pinnedViews") as? PinnedScrollableViews ?? []
    }
    @MainActor func marked<ID: Hashable>(_ type: ID.Type) -> some View {
        let range = Mirror(reflecting: rows).descendant("data") as? Range<Int>
        return _VariadicView.Tree(AnchoredRows17<ID>(range: range)) { rows }
    }
}

extension VStack: VisibleRows17 {
    fileprivate func observed<ID: Hashable>(_ type: ID.Type) -> AnyView? {
        guard let info = RowStorage17<Content, HorizontalAlignment>(self) else { return nil }
        return AnyView(SwiftUI.VStack(alignment: info.alignment, spacing: info.spacing) { info.marked(type) })
    }
}

extension HStack: VisibleRows17 {
    fileprivate func observed<ID: Hashable>(_ type: ID.Type) -> AnyView? {
        guard let info = RowStorage17<Content, VerticalAlignment>(self) else { return nil }
        return AnyView(SwiftUI.HStack(alignment: info.alignment, spacing: info.spacing) { info.marked(type) })
    }
}

extension LazyVStack: VisibleRows17 {
    fileprivate func observed<ID: Hashable>(_ type: ID.Type) -> AnyView? {
        guard let info = RowStorage17<Content, HorizontalAlignment>(self) else { return nil }
        return AnyView(SwiftUI.LazyVStack(alignment: info.alignment, spacing: info.spacing, pinnedViews: info.pinned) { info.marked(type) })
    }
}

extension LazyHStack: VisibleRows17 {
    fileprivate func observed<ID: Hashable>(_ type: ID.Type) -> AnyView? {
        guard let info = RowStorage17<Content, VerticalAlignment>(self) else { return nil }
        return AnyView(SwiftUI.LazyHStack(alignment: info.alignment, spacing: info.spacing, pinnedViews: info.pinned) { info.marked(type) })
    }
}

@_silgen_name("encore_watch_layout_targets")
@MainActor public func watchLayoutTargets<Source: View, ID: Hashable>(_ source: Source, _ type: ID.Type, _ threshold: Double,
                                                                     _ report: @escaping ([AnyHashable]) -> Void) -> AnyView {
    guard let scroll = (source as? any VisibleScroll17)?.observedScroll(type) else {
        return watchTargets(AnyView(source), type, threshold, report)
    }
    return AnyView(scroll.overlayPreferenceValue(TargetBounds17<ID>.self) { entries in
        GeometryReader { geometry in
            let viewport = CGRect(origin: .zero, size: geometry.size)
            let ids: [AnyHashable] = entries.compactMap { entry in
                let frame = geometry[entry.bounds]
                let seen = viewport.intersection(frame)
                guard !frame.isEmpty, !seen.isEmpty,
                      (seen.width / frame.width) * (seen.height / frame.height) >= CGFloat(threshold) else { return nil }
                return AnyHashable(entry.id)
            }
            Color.clear.onChange(of: ids, initial: true) { _, value in report(value) }
        }.allowsHitTesting(false).accessibilityHidden(true)
    })
}
