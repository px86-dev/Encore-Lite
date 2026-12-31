import SwiftUI
import UIKit

// MARK: - Pinned scrollable views

public struct PinnedScrollableViews: OptionSet {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let sectionHeaders = PinnedScrollableViews(rawValue: 1 << 0)
    public static let sectionFooters = PinnedScrollableViews(rawValue: 1 << 1)
}

// MARK: - Eager lazy stacks

public struct LazyHStack<Content>: View where Content: View {
    private let alignment: VerticalAlignment
    private let spacing: CGFloat?
    private let content: Content

    public init(
        alignment: VerticalAlignment = .center,
        spacing: CGFloat? = nil,
        pinnedViews: PinnedScrollableViews = PinnedScrollableViews(),
        @ViewBuilder content: () -> Content
    ) {
        self.alignment = alignment
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        // Pinned views need lazy layout; the eager fallback keeps alignment, spacing and content.
        HStack(alignment: alignment, spacing: spacing) { content }
    }
}

public struct LazyVStack<Content>: View where Content: View {
    private let alignment: HorizontalAlignment
    private let spacing: CGFloat?
    private let content: Content

    public init(
        alignment: HorizontalAlignment = .center,
        spacing: CGFloat? = nil,
        pinnedViews: PinnedScrollableViews = PinnedScrollableViews(),
        @ViewBuilder content: () -> Content
    ) {
        self.alignment = alignment
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        // Pinned views need lazy layout; the eager fallback keeps alignment, spacing and content.
        VStack(alignment: alignment, spacing: spacing) { content }
    }
}

// MARK: - Label markup and styles

public struct LabelStyleConfiguration {
    public struct Title: View {
        private let view: AnyView

        fileprivate init(_ view: AnyView) {
            self.view = view
        }

        public var body: AnyView { view }
    }

    public struct Icon: View {
        private let view: AnyView

        fileprivate init(_ view: AnyView) {
            self.view = view
        }

        public var body: AnyView { view }
    }

    private let storedTitle: Title
    private let storedIcon: Icon

    fileprivate init(title: Title, icon: Icon) {
        storedTitle = title
        storedIcon = icon
    }

    public var title: Title { storedTitle }
    public var icon: Icon { storedIcon }
}

public protocol LabelStyle {
    associatedtype Body: View

    @ViewBuilder func makeBody(configuration: Self.Configuration) -> Self.Body

    typealias Configuration = LabelStyleConfiguration
}

private struct EncoreLabelStyleKey: EnvironmentKey {
    static var defaultValue: (LabelStyleConfiguration) -> AnyView {
        return { configuration in
            AnyView(HStack(spacing: 4) {
                configuration.icon
                configuration.title
            })
        }
    }
}

extension EnvironmentValues {
    fileprivate var encoreLabelStyle: (LabelStyleConfiguration) -> AnyView {
        get { self[EncoreLabelStyleKey.self] }
        set { self[EncoreLabelStyleKey.self] = newValue }
    }
}

private struct EncoreLabelBody: View {
    let configuration: LabelStyleConfiguration
    private var style = Environment(\.encoreLabelStyle)

    var body: AnyView {
        style.wrappedValue(configuration)
    }
}

public struct Label<Title, Icon>: View where Title: View, Icon: View {
    private let title: Title
    private let icon: Icon

    public init(
        @ViewBuilder title: () -> Title,
        @ViewBuilder icon: () -> Icon
    ) {
        self.title = title()
        self.icon = icon()
    }

    public var body: some View {
        EncoreLabelBody(configuration: LabelStyleConfiguration(
            title: LabelStyleConfiguration.Title(AnyView(title)),
            icon: LabelStyleConfiguration.Icon(AnyView(icon))
        ))
    }
}

extension Label where Title == Text, Icon == Image {
    public init(_ titleKey: LocalizedStringKey, image name: String) {
        self.init(title: { Text(titleKey) }, icon: { Image(name) })
    }

    public init(_ titleKey: LocalizedStringKey, systemImage name: String) {
        self.init(title: { Text(titleKey) }, icon: { Image(systemName: name) })
    }

    @_disfavoredOverload
    public init<S>(_ title: S, image name: String) where S: StringProtocol {
        self.init(title: { Text(title) }, icon: { Image(name) })
    }

    @_disfavoredOverload
    public init<S>(_ title: S, systemImage name: String) where S: StringProtocol {
        self.init(title: { Text(title) }, icon: { Image(systemName: name) })
    }
}

extension Label where Title == LabelStyleConfiguration.Title, Icon == LabelStyleConfiguration.Icon {
    public init(_ configuration: LabelStyleConfiguration) {
        self.init(title: { configuration.title }, icon: { configuration.icon })
    }
}

extension View {
    public func labelStyle<S: LabelStyle>(_ style: S) -> some View {
        environment(\.encoreLabelStyle) { configuration in
            AnyView(style.makeBody(configuration: configuration))
        }
    }
}

// MARK: - Indeterminate progress view

private struct EncoreActivityIndicator: UIViewRepresentable {
    func makeUIView(context: Context) -> UIActivityIndicatorView {
        let indicator = UIActivityIndicatorView(style: .medium)
        indicator.startAnimating()
        return indicator
    }

    func updateUIView(_ uiView: UIActivityIndicatorView, context: Context) {
        if !uiView.isAnimating {
            uiView.startAnimating()
        }
    }
}

public struct ProgressView<Label, CurrentValueLabel>: View where Label: View, CurrentValueLabel: View {
    public var body: some View {
        EncoreActivityIndicator()
    }
}

extension ProgressView where CurrentValueLabel == EmptyView {
    public init() where Label == EmptyView {}
}
