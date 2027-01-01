import SwiftUI

#if ENCORE_IOS17 || ENCORE_IOS26
// 17.0 provides TextRenderer.draw, Text.Layout, LayoutKey and all three
// GraphicsContext.draw overloads. Keep their actual runs, origins, advances,
// custom attributes and glyph drawing. Some SDKs reference these normally
// inlined accessors out of line, including via weak imports.
extension Text.Layout {
    public var startIndex: Int { 0 }

    public var isTruncated: Bool {
        // 17.0 has no public truncation query. Only accept a positive
        // truncation flag in the native layout or its last line. Ellipses,
        // sparse character indices, RTL and ligatures are not evidence.
        if let result = encoreTruncation17(self) { return result }
        guard endIndex > 0 else { return false }
        return encoreTruncation17(self[endIndex - 1]) ?? false
    }
}

private func encoreTruncation17(_ value: Any) -> Bool? {
    // Use named flags only. Never depend on offsets into resilient types,
    // stringify user text or walk attributes / user-provided objects.
    func flag(_ mirror: Mirror) -> Bool? {
        for item in mirror.children {
            switch item.label {
            case "isTruncated", "_isTruncated", "truncated", "_truncated":
                if let result = item.value as? Bool { return result }
            default: break
            }
        }
        return nil
    }
    let mirror = Mirror(reflecting: value)
    if let result = flag(mirror) { return result }
    for item in mirror.children {
        switch item.label {
        case "storage", "_storage", "layout", "_layout", "line", "_line":
            if let result = flag(Mirror(reflecting: item.value)) { return result }
        default: break
        }
    }
    return nil
}

extension Text.Layout.Line {
    public var startIndex: Int { 0 }
}

extension Text.Layout.Run {
    public var startIndex: Int { 0 }
}

extension Text.Layout.TypographicBounds {
    public var rect: CGRect {
        CGRect(x: origin.x, y: origin.y - ascent, width: width, height: ascent + descent)
    }
}

extension Text.Layout.DrawingOptions {
    @_silgen_name("$s7SwiftUI4TextV6LayoutV14DrawingOptionsV8rawValueAGs6UInt32V_tcfC")
    public init(encoreRawValue17 bits: UInt32) {
        // The SDK declares this @frozen OptionSet as exactly one UInt32.
        // Calling the inlined rawValue initializer by its original name
        // here can resolve to this very entry point under module-abi-name.
        self = unsafeBitCast(bits, to: Self.self)
    }

    public static var disablesSubpixelQuantization: Self { Self(encoreRawValue17: 1 << 0) }
}

// The preference itself, its getter and reduction are native. New clients
// can also import the property descriptor for the empty default.
extension Text.LayoutKey {
    public static var defaultValue: [AnchoredLayout] { [] }
}

// TextProxy was added with the iOS 18 sizing witness. A proxy is useful
// only with an actual resolved text. 17.0 does layout itself and does not
// dispatch this witness, so the shim never synthesizes a private layout.
public struct TextProxy {
    private let resolved: GraphicsContext.ResolvedText

    init(resolved: GraphicsContext.ResolvedText) { self.resolved = resolved }

    public func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
        let limit = proposal.replacingUnspecifiedDimensions(
            by: CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        )
        return resolved.measure(in: limit)
    }
}

extension TextRenderer {
    // Generic protocol extensions use the same Self metadata and witness
    // arguments as the dispatch thunks. 17.0 has no slots to dereference
    // for these methods. Use the SDK's defaults for direct client calls.
    @_silgen_name("$s7SwiftUI12TextRendererP12sizeThatFits8proposal4textSo6CGSizeVAA16ProposedViewSizeV_AA0C5ProxyVtFTj")
    public func encoreSizeThatFits17(proposal: ProposedViewSize, text: TextProxy) -> CGSize {
        text.sizeThatFits(proposal)
    }

    public var displayPadding: EdgeInsets {
        @_silgen_name("$s7SwiftUI12TextRendererP14displayPaddingAA10EdgeInsetsVvgTj")
        get { EdgeInsets() }
    }
}
#else
// Text.Layout is only reached from a TextRenderer's draw(layout:), which iOS 16 never calls. The types let an
// app's renderer and its conformances load; every collection is empty.
extension Text {
    @available(iOS 17.0, *)
    public struct Layout: RandomAccessCollection {
        public struct TypographicBounds: Equatable {
            public var origin: CGPoint = .zero
            public var width: CGFloat = 0
            public var ascent: CGFloat = 0
            public var descent: CGFloat = 0
            public var leading: CGFloat = 0
            public var rect: CGRect { CGRect(x: origin.x, y: origin.y - ascent, width: width, height: ascent + descent) }
        }

        public struct DrawingOptions: OptionSet {
            public let rawValue: UInt32
            public init(rawValue: UInt32) { self.rawValue = rawValue }
            public static var disablesSubpixelQuantization: DrawingOptions { DrawingOptions(rawValue: 1) }
        }

        @frozen public struct CharacterIndex: Comparable, Hashable, Strideable, Sendable {
            @usableFromInline var value: Int
            @usableFromInline init(value: Int) { self.value = value }
            public static func < (lhs: Self, rhs: Self) -> Bool { lhs.value < rhs.value }
            public func advanced(by n: Int) -> Self { Self(value: value + n) }
            public func distance(to other: Self) -> Int { other.value - value }
        }

        public struct RunSlice {
            public var characterIndices: [CharacterIndex] { [] }
            public var typographicBounds: TypographicBounds { TypographicBounds() }
        }

        public struct Run: RandomAccessCollection {
            public var characterIndices: [CharacterIndex] { [] }
            public subscript<T: TextAttribute>(key: T.Type) -> T? { nil }
            let items: [RunSlice]
            public var startIndex: Int { 0 }
            public var endIndex: Int { items.count }
            public subscript(position: Int) -> RunSlice { items[position] }
        }

        public struct Line: RandomAccessCollection {
            let items: [Run]
            public var startIndex: Int { 0 }
            public var endIndex: Int { items.count }
            public subscript(position: Int) -> Run { items[position] }
        }

        let items: [Line]
        public var startIndex: Int { 0 }
        public var endIndex: Int { items.count }
        public subscript(position: Int) -> Line { items[position] }
    }
}

extension GraphicsContext {
    @available(iOS 17.0, *)
    public func draw(_ slice: Text.EncoreSwiftUIMissing::Layout.RunSlice, options: Text.EncoreSwiftUIMissing::Layout.DrawingOptions = .init()) {}
}

@available(iOS 17.0, *)
public struct TextProxy {
    public func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }
}
#endif
