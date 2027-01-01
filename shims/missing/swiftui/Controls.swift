// WidgetKit additions on iOS 16. There is no Control Center gallery, so control configurations only need to be
// declarable inside a WidgetBundle: they are never evaluated (see shims/widgets/ControlWidget.swift).
//
// Module WidgetKit (module-abi-name).
import SwiftUI
import WidgetKit
#if !ENCORE_IOS15
import AppIntents
#endif

@available(iOS 18.0, *)
public struct ControlWidgetButtonDefaultActionLabel: View {
    public var body: some View { EmptyView() }
}

#if !ENCORE_IOS15
@available(iOS 18.0, *)
public struct ControlWidgetButton<Label: View, ActionLabel: View, Action>: ControlWidgetTemplate {
    public typealias Body = ControlWidgetButton<Label, ActionLabel, Action>
    let action: Action
    let label: () -> Label
    public var body: ControlWidgetButton<Label, ActionLabel, Action> { return self }
    public static var _controlType: any Any.Type { Self.self }
    // Declared in the type, not a constrained extension: the mangled name differs.
    public init(action: Action, @ViewBuilder label: @escaping () -> Label)
        where ActionLabel == ControlWidgetButtonDefaultActionLabel, Action: AppIntent {
        self.action = action
        self.label = label
    }
    public init(action: Action, @ViewBuilder label: @escaping () -> Label)
        where ActionLabel == ControlWidgetButtonDefaultActionLabel, Action: OpenIntent {
        self.action = action
        self.label = label
    }
}
#endif

@available(iOS 18.0, *)
public struct StaticControlConfiguration<Content: ControlWidgetTemplate>: ControlWidgetConfiguration {
    public typealias Body = StaticControlConfiguration<Content>
    let kind: String
    let content: () -> Content
    public init(kind: String, content: @escaping () -> Content) {
        self.kind = kind
        self.content = content
    }
    public var body: StaticControlConfiguration<Content> { return self }
}

@available(iOS 18.0, *)
extension ControlWidgetConfiguration {
    public func displayName(_ displayName: LocalizedStringResource) -> some ControlWidgetConfiguration { self }
    public func description(_ description: LocalizedStringResource) -> some ControlWidgetConfiguration { self }
}

// iOS 16's WidgetKit never asks for relevance.
public struct WidgetRelevance<Configuration> {
    public init() {}
}

extension TimelineProvider {
    public func relevance() async -> WidgetRelevance<Void> { WidgetRelevance() }
}

extension IntentTimelineProvider {
    public func relevance() async -> WidgetRelevance<Intent> { WidgetRelevance() }
}
