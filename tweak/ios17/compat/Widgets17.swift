// WidgetKit of iOS 18 for iOS 17.0: modifiers that only change things iOS 17.0 does not show, and the types they take.
// Module WidgetKit (module-abi-name). Without them the descriptor of a widget's `some WidgetConfiguration` is NULL and its extension stops.
import AppIntents
import SwiftUI
import WidgetKit

// An activity on an Apple Watch or in CarPlay: neither shows one of an iPhone with iOS 17.
public enum ActivityFamily: CaseIterable, Hashable, Sendable {
    case small
    case medium
}

private struct ActivityFamilyKey: EnvironmentKey { static let defaultValue = ActivityFamily.medium }

extension EnvironmentValues {
    public var activityFamily: ActivityFamily {
        get { self[ActivityFamilyKey.self] }
        set { self[ActivityFamilyKey.self] = newValue }
    }
}

extension WidgetConfiguration {
    @MainActor @preconcurrency public func supplementalActivityFamilies(_ families: [ActivityFamily]) -> some WidgetConfiguration { self }
    @MainActor @preconcurrency public func promptsForUserConfiguration() -> some WidgetConfiguration { self }
}

// Tinted Home Screens are new in iOS 18: a widget always has its own colours here.
public struct WidgetAccentedRenderingMode: Equatable, Sendable {
    let mode: Int
    public static let accented = WidgetAccentedRenderingMode(mode: 0)
    public static let desaturated = WidgetAccentedRenderingMode(mode: 1)
    public static let accentedDesaturated = WidgetAccentedRenderingMode(mode: 2)
    public static let fullColor = WidgetAccentedRenderingMode(mode: 3)
}

extension Image {
    public func widgetAccentedRenderingMode(_ renderingMode: WidgetAccentedRenderingMode?) -> some View { self }
}

// iOS 17.0 never asks a provider when its widget is relevant.
extension AppIntentTimelineProvider {
    public func relevance() async -> WidgetRelevance<Intent> { WidgetRelevance() }
}

extension WidgetLocation {
    // iOS 17 has no CarPlay widgets.
    public static var carPlay: WidgetLocation {
        @_silgen_name("$s9WidgetKit0A8LocationV7carPlayACvgZ")
        get { .standBy }
    }
}
