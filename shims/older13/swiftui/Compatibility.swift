// SwiftUI requirements and search overloads that Last.fm's bundled RealmSwift weakly imports on iOS 13.
import SwiftUI

extension EnvironmentKey {
    public static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool { false }
}

extension EnvironmentKey where Value: Equatable {
    public static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool { lhs == rhs }
}

extension DynamicProperty {
    public static var _propertyBehaviors: UInt32 { 0 }
}

extension View {
    public func searchable<S: View>(
        text: Binding<String>,
        placement: EncoreUI13::SearchFieldPlacement = .automatic,
        prompt: Text? = nil,
        @ViewBuilder suggestions: () -> S
    ) -> some View {
        // iOS 13 has no suggestions list; keep the content and drop the closure.
        searchable(text: text, placement: placement, prompt: prompt)
    }

    public func searchable<S: View>(
        text: Binding<String>,
        placement: EncoreUI13::SearchFieldPlacement = .automatic,
        prompt: LocalizedStringKey,
        @ViewBuilder suggestions: () -> S
    ) -> some View {
        searchable(text: text, placement: placement, prompt: prompt)
    }

    @_disfavoredOverload
    public func searchable<V: View, S: StringProtocol>(
        text: Binding<String>,
        placement: EncoreUI13::SearchFieldPlacement = .automatic,
        prompt: S,
        @ViewBuilder suggestions: () -> V
    ) -> some View {
        searchable(text: text, placement: placement, prompt: Text(prompt))
    }
}
