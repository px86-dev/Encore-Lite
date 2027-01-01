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

// Keep full-color Home Screen artwork intact. Use the system's accent group
// and luminance mask only in hosts that actually report accented rendering.
public struct WidgetAccentedRenderingMode: Equatable, Sendable {
    let mode: Int
    public static let accented = WidgetAccentedRenderingMode(mode: 0)
    public static let desaturated = WidgetAccentedRenderingMode(mode: 1)
    public static let accentedDesaturated = WidgetAccentedRenderingMode(mode: 2)
    public static let fullColor = WidgetAccentedRenderingMode(mode: 3)
}

private struct AccentImage17: View {
    let image: Image
    let mode: WidgetAccentedRenderingMode?
    @Environment(\.widgetRenderingMode) private var rendering

    @ViewBuilder var body: some View {
        if rendering == .accented, let mode {
            switch mode.mode {
            case 0: image.renderingMode(.template).widgetAccentable()
            case 1: image.luminanceToAlpha().widgetAccentable(false)
            case 2: image.luminanceToAlpha().widgetAccentable()
            default: image.renderingMode(.original).widgetAccentable(false)
            }
        } else {
            image
        }
    }
}
extension Image {
    public func widgetAccentedRenderingMode(_ renderingMode: WidgetAccentedRenderingMode?) -> some View {
        AccentImage17(image: self, mode: renderingMode)
    }
}

// iOS 17.0 never asks a provider when its widget is relevant.
extension AppIntentTimelineProvider {
    public func relevance() async -> WidgetRelevance<Intent> { WidgetRelevance() }
}
