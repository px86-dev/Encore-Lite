// The direction of text, iOS 26. Module SwiftUI (module-abi-name). Whether text runs as the layout does, or as what is written says. iOS 17 has no such choice, so the view stays as it is. Without the type of what
// writingDirection gives back, the view cannot be made at all (Pachat, issue 262).
import SwiftUI

extension Text {
    public struct WritingDirectionStrategy: Hashable, Sendable {
        private let kind: UInt8
        public static var layoutBased: Self { Self(kind: 0) }
        public static var contentBased: Self { Self(kind: 1) }
        public static var `default`: Self { Self(kind: 2) }
    }
    public struct AlignmentStrategy: Hashable, Sendable {
        private let kind: UInt8
        public static var layoutBased: Self { Self(kind: 0) }
        public static var writingDirectionBased: Self { Self(kind: 1) }
        public static var `default`: Self { Self(kind: 2) }
    }
}
extension View {
    nonisolated public func writingDirection(strategy: Text.EncoreTextDirection::WritingDirectionStrategy) -> some View { modifier(EmptyModifier()) }
    nonisolated public func multilineTextAlignment(strategy: Text.EncoreTextDirection::AlignmentStrategy) -> some View { modifier(EmptyModifier()) }
}
