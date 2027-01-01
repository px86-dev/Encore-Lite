// Compile against the real SDK, without importing any of the fallback sources.
// Omitting 'in:' deliberately exercises the SDK's default shape and witnesses.
import CoreText
import SwiftUI
import Symbols
import UIKit

@MainActor public func glassSample(_ namespace: Namespace.ID) -> some View {
    GlassEffectContainer(spacing: 12) {
        HStack {
            Image(systemName: "cloud")
                .glassEffect(.regular.interactive())
                .glassEffectID("cloud", in: namespace)
                .glassEffectTransition(.materialize)
            Image(systemName: "sun.max")
                .glassEffect(.clear.tint(.blue), in: Circle())
                .glassEffectUnion(id: 1, namespace: namespace)
            Button("OK") {}.buttonStyle(.glass(.clear))
            Button(role: .confirm) {}.buttonStyle(.glassProminent).buttonSizing(.flexible)
            Button(role: .close) {}.labelReservedIconWidth(20).labelIconToTitleSpacing(6)
        }
    }
}

@MainActor public struct AccessorySample: View {
    private struct Accessory: View {
        @Environment(\.tabViewBottomAccessoryPlacement) private var placement
        var body: some View { Text(placement == .expanded ? "Expanded" : "Inline") }
    }
    public var body: some View {
        Text("List")
            .tabViewBottomAccessory { Accessory() }
            .safeAreaBar(edge: .top) { Text("Toolbar") }
            .safeAreaBar(edge: .leading) { Text("Side") }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollEdgeEffectHidden(false, for: .top)
            .tabBarMinimizeBehavior(.onScrollDown)
            .listSectionIndexVisibility(.hidden)
            .sliderThumbVisibility(.hidden)
            .backgroundExtensionEffect()
            .searchToolbarBehavior(.minimize)
            .toolbar {
                ToolbarSpacer(.fixed)
                ToolbarSpacer(.flexible)
                DefaultToolbarItem(kind: .search)
            }
    }
}

@available(iOS 26.1, *)
@MainActor public func accessoryEnabledSample() -> some View {
    Text("List").tabViewBottomAccessory(isEnabled: true) { Text("On") }
}

@MainActor public func glassButtons() -> [UIButton.Configuration] {
    [.glass(), .clearGlass(), .prominentGlass(), .prominentClearGlass()]
}

@MainActor public func inlineBar() -> some View {
    Text("Page").safeAreaBar(edge: .bottom) {
        Image(systemName: "cloud")
        Text("TXT")
    }.toolbar {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("Cloud") {}
            Button("Format") {}
        }.sharedBackgroundVisibility(.visible)
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) {
            Image(systemName: "ellipsis")
        }.sharedBackgroundVisibility(.hidden)
    }
}

@MainActor public func transitionSample(_ transition: UISymbolContentTransition?) -> UISymbolContentTransition? {
    var config = UIButton.Configuration.glass()
    config.symbolContentTransition = transition
    return config.symbolContentTransition
}

@MainActor public func glassView() -> UIVisualEffectView {
    let glass = UIGlassEffect(style: .regular)
    glass.isInteractive = true
    glass.tintColor = .systemBlue
    let host = UIVisualEffectView(effect: UIGlassContainerEffect())
    host.contentView.addSubview(UIVisualEffectView(effect: glass))
    return host
}

@MainActor public func tabShelf(_ tabs: UITabBarController, _ item: UIBarButtonItem) -> String? {
    let accessory = UITabAccessory(contentView: UILabel())
    accessory.contentView.registerForTraitChanges([UITraitTabAccessoryEnvironment.self]) {
        (view: UIView, _: UITraitCollection) in
        view.isHidden = view.traitCollection.tabAccessoryEnvironment == .inline
    }
    tabs.bottomAccessory = accessory
    tabs.setBottomAccessory(nil, animated: true)
    item.badge = .indicator()
    item.badge = .string("New")
    var badge = UIBarButtonItem.Badge.count(7)
    badge.foregroundColor = .white
    badge.backgroundColor = .systemRed
    badge.font = .preferredFont(forTextStyle: .caption1)
    item.badge = badge
    return item.badge?.stringValue
}

@MainActor public func cornerSample() -> some View {
    VStack {
        Text("Card").glassEffect(.regular, in: ConcentricRectangle())
        Text("Inset").glassEffect(.clear, in: .rect(corners: .concentric(minimum: .fixed(12))))
        ConcentricRectangle(uniformTopCorners: 16, uniformBottomCorners: 8.5)
    }
}

@MainActor public func cardCorners() -> [UICornerConfiguration] {
    [.corners(radius: .containerConcentric(minimum: 6)),
     .uniformEdges(topRadius: .fixed(20), bottomRadius: .fixed(8)),
     .uniformTopRadius(.fixed(18)), .uniformLeftRadius(.fixed(16)),
     .uniformBottomRadius(.fixed(12)), .uniformRightRadius(.fixed(8))]
}

@MainActor public func scrollAndSymbols(_ scroll: UIScrollView, _ view: UIView, _ nav: UINavigationItem) -> some View {
    let interaction = UIScrollEdgeElementContainerInteraction()
    interaction.scrollView = scroll
    interaction.edge = .bottom
    view.addInteraction(interaction)
    scroll.topEdgeEffect.style = .soft
    scroll.bottomEdgeEffect.isHidden = true
    view.cornerConfiguration = .capsule(maximumRadius: 12)
    nav.subtitle = "Details"
    let _ = [DrawOnSymbolEffect.drawOn.wholeSymbol, DrawOnSymbolEffect.drawOn.individually]
    let _ = [DrawOffSymbolEffect.drawOff.byLayer, DrawOffSymbolEffect.drawOff.nonReversed, DrawOffSymbolEffect.drawOff.reversed]
    return Image(systemName: "star")
        .navigationSubtitle("Subtitle")
        .transition(.symbolEffect(.drawOn.byLayer))
}

@MainActor public func textSample(_ font: Font, in context: Font.Context) -> some View {
    let size = font.resolve(in: context).pointSize
    return Text("A").font(font.scaled(by: 1.2)).lineHeight(.exact(points: size * 1.5))
}

@MainActor public func subtitleSample(_ resource: LocalizedStringResource, _ toolbar: SearchToolbarBehavior) -> some View {
    Text(verbatim: String(toolbar.hashValue))
        .navigationSubtitle(resource)
}

@MainActor public func mirroredBackground(_ view: UIView, enabled: Bool) -> UIBackgroundExtensionView {
    let extensionView = UIBackgroundExtensionView(frame: view.frame)
    extensionView.automaticallyPlacesContentView = enabled
    extensionView.contentView = view
    return extensionView
}

@MainActor public func extendedBackground(enabled: Bool) -> some View {
    Color.blue.backgroundExtensionEffect(isEnabled: enabled)
}
