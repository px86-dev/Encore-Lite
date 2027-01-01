#if ENCORE_MOBILE
import SwiftUI

// iOS 17 added Color(_: some ShapeStyle) for styles that resolve to Color.Resolved. Apps define their palette that way, a style whose resolve(in:)
// looks at light and dark: until 0.6.8 all of those became `.primary`, black text on a black page (Pickle, issues 171 and 214).
private let lock = NSLock()
nonisolated(unsafe) private var known: [AnyHashable: Color] = [:]

extension Color {
    @_silgen_name("$s7SwiftUI5ColorVyACxcSHRzAA10ShapeStyleRzAC8ResolvedVAeaDPRtzlufC")
    public init<S: Hashable & ShapeStyle>(encoreStyle style: __owned S) {
        if let color = style as? Color { self = color; return }
        // Of equal styles the same color: SwiftUI draws again what is not equal to what was there.
        let key = AnyHashable(style)
        lock.lock(); let before = known[key]; lock.unlock()
        if let before { self = before; return }
        guard let color = encoreCustomColor(style) ?? encoreColor(of: style) else { self = .primary; return }
        lock.lock(); if known.count < 4096 { known[key] = color }; lock.unlock()
        self = color
    }
}
#endif
