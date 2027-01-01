// Adapted from px86-dev/Encore-Lite at 0e5d4c7, with iOS 17 text resolution.
// Scope direction changes to the text itself. Mirroring a stack or a whole
// navigation controller would reorder controls unrelated to the paragraph.
import Foundation

enum EncoreParagraph17 {
    // UAX #9 P2/P3. Ignore numbers, punctuation and isolated runs, including
    // nested isolates. Fall back to the layout for a neutral first paragraph.
    private static let directional = try? NSRegularExpression(
        pattern: #"(\p{bc=L})|(\p{bc=R}|\p{bc=AL})|([\u2066-\u2068])|(\u2069)|(\p{bc=B})"#
    )

    static func isRTL(_ text: String, fallback: Bool) -> Bool {
        var result = fallback
        var isolates = 0
        directional?.enumerateMatches(in: text, range: NSRange(text.startIndex..., in: text)) { match, _, stop in
            guard let match else { return }
            if match.range(at: 5).location != NSNotFound { stop.pointee = true }
            else if match.range(at: 3).location != NSNotFound { isolates += 1 }
            else if match.range(at: 4).location != NSNotFound { isolates = max(0, isolates - 1) }
            else if isolates == 0 {
                result = match.range(at: 2).location != NSNotFound
                stop.pointee = true
            }
        }
        return result
    }
}

#if compiler(>=6.3) && !ENCORE_DIRECTION_TEST
import SwiftUI

extension Text {
    public struct WritingDirectionStrategy: Hashable, Sendable {
        private let followsContent: Bool
        public static let layoutBased = Self(followsContent: false)
        public static let contentBased = Self(followsContent: true)
        public static let `default` = Self.contentBased
    }
    public struct AlignmentStrategy: Hashable, Sendable {
        private let followsWriting: Bool
        public static let layoutBased = Self(followsWriting: false)
        public static let writingDirectionBased = Self(followsWriting: true)
        public static let `default` = Self.layoutBased
    }
}

private typealias Direction17 = Text.EncoreTextDirection::WritingDirectionStrategy
private typealias Alignment17 = Text.EncoreTextDirection::AlignmentStrategy

private struct WritingKey17: EnvironmentKey {
    static let defaultValue = Direction17.default
}
private struct AlignmentKey17: EnvironmentKey {
    static let defaultValue = Alignment17.default
}
private extension EnvironmentValues {
    var encoreWriting17: Direction17 {
        get { self[WritingKey17.self] }
        set { self[WritingKey17.self] = newValue }
    }
    var encoreAlignment17: Alignment17 {
        get { self[AlignmentKey17.self] }
        set { self[AlignmentKey17.self] = newValue }
    }
}

private struct ParagraphModifier17: ViewModifier {
    let text: Text?
    let direction: Direction17?
    let alignment: Alignment17?
    @Environment(\.self) private var environment

    nonisolated init(text: Text?, direction: Direction17? = nil, alignment: Alignment17? = nil) {
        self.text = text
        self.direction = direction
        self.alignment = alignment
    }

    func body(content: Content) -> some View {
        let writing = direction ?? environment.encoreWriting17
        let alignment = alignment ?? environment.encoreAlignment17
        if let text {
            let layout = environment.layoutDirection
            let rtl = layout == .rightToLeft
            let followsContent = writing == .contentBased
            let textRTL = followsContent ? EncoreParagraph17.isRTL(text._resolveText(in: environment), fallback: rtl) : rtl
            // TextAlignment is semantic. Keep the original physical edge
            // when only the writing direction changes.
            let flip = textRTL != rtl && alignment == .layoutBased
            let edge = environment.multilineTextAlignment
            content
                .environment(\.layoutDirection, textRTL ? .rightToLeft : .leftToRight)
                .multilineTextAlignment(!flip || edge == .center ? edge : (edge == .leading ? .trailing : .leading))
        } else {
            // Preserve controls' native editing direction and forward the
            // other strategy when modifiers are chained in either order.
            content
                .environment(\.encoreWriting17, writing)
                .environment(\.encoreAlignment17, alignment)
        }
    }
}

extension View {
    nonisolated public func writingDirection(strategy: Text.EncoreTextDirection::WritingDirectionStrategy) -> some View {
        modifier(ParagraphModifier17(text: self as? Text, direction: strategy))
    }
    nonisolated public func multilineTextAlignment(strategy: Text.EncoreTextDirection::AlignmentStrategy) -> some View {
        modifier(ParagraphModifier17(text: self as? Text, alignment: strategy))
    }
}
#elseif !ENCORE_DIRECTION_TEST
#error("TextDirection17 requires the ModuleSelector compiler")
#endif
