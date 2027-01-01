// The height of a line of text (iOS 26). Module CoreText (module-abi-name), where Apple has it.
#if ENCORE_CORETEXT_ATTRS
import Foundation

// Compiled alongside CoreTextAttributes.swift so the view modifier and attributed-run key
// share the same Codable storage and public LineHeight metadata.
@_silgen_name("encore_line_height_rule")
public func encoreLineHeightRule(_ height: AttributedString.LineHeight, _ factor: inout CGFloat, _ points: inout CGFloat) {
    switch height.baselineInterval {
    case .variable: (factor, points) = (0, 0)
    case .multiple(let value): (factor, points) = (value, 0)
    case .leading(let value): (factor, points) = (1, value)
    case .exact(let value): (factor, points) = (0, value)
    }
}
#else
import CoreText
import Foundation

extension AttributedString {
    public struct LineHeight: Codable, Hashable, Sendable {
        enum Rule: Codable, Hashable, Sendable { case variable, multiple(CGFloat), leading(CGFloat), exact(CGFloat) }
        let rule: Rule
        public static var variable: AttributedString.EncoreLineHeight::LineHeight { .init(rule: .variable) }
        public static var normal: AttributedString.EncoreLineHeight::LineHeight { .init(rule: .multiple(1.2)) }
        public static var tight: AttributedString.EncoreLineHeight::LineHeight { .init(rule: .multiple(1.1)) }
        public static var loose: AttributedString.EncoreLineHeight::LineHeight { .init(rule: .multiple(1.5)) }
        public static func multiple(factor: CGFloat) -> AttributedString.EncoreLineHeight::LineHeight { .init(rule: .multiple(factor)) }
        public static func leading(increase: CGFloat) -> AttributedString.EncoreLineHeight::LineHeight { .init(rule: .leading(increase)) }
        public static func exact(points: CGFloat) -> AttributedString.EncoreLineHeight::LineHeight { .init(rule: .exact(points)) }
    }
}

// For View.lineHeight (Text26.swift), which is in another module: points = size of the font * factor + points. Neither: the font's own height.
@_silgen_name("encore_line_height_rule")
public func encoreLineHeightRule(_ height: AttributedString.EncoreLineHeight::LineHeight, _ factor: inout CGFloat, _ points: inout CGFloat) {
    switch height.rule {
    case .variable: (factor, points) = (0, 0)
    case .multiple(let value): (factor, points) = (value, 0)
    case .leading(let value): (factor, points) = (1, value)
    case .exact(let value): (factor, points) = (0, value)
    }
}
#endif
