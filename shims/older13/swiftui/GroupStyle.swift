import SwiftUI

// MARK: - Control groups

public struct ControlGroupStyleConfiguration {
    public struct Content: View {
        private let view: AnyView

        fileprivate init(_ view: AnyView) {
            self.view = view
        }

        public var body: AnyView { view }
    }

    private let storedContent: Content

    fileprivate init(content: Content) {
        storedContent = content
    }

    public var content: Content { storedContent }
}

public protocol ControlGroupStyle {
    associatedtype Body: View

    @ViewBuilder func makeBody(configuration: Self.Configuration) -> Self.Body

    typealias Configuration = EncoreUI13::ControlGroupStyleConfiguration
}

private struct EncoreControlGroupStyleKey: EnvironmentKey {
    static var defaultValue: (EncoreUI13::ControlGroupStyleConfiguration) -> AnyView {
        return { configuration in
            AnyView(HStack {
                configuration.content
            })
        }
    }
}

extension EnvironmentValues {
    fileprivate var encoreControlGroupStyle: (EncoreUI13::ControlGroupStyleConfiguration) -> AnyView {
        get { self[EncoreControlGroupStyleKey.self] }
        set { self[EncoreControlGroupStyleKey.self] = newValue }
    }
}

private struct EncoreControlGroupBody: View {
    let configuration: EncoreUI13::ControlGroupStyleConfiguration
    private var style = Environment(\.encoreControlGroupStyle)

    var body: AnyView {
        style.wrappedValue(configuration)
    }
}

public struct ControlGroup<Content>: View where Content: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        EncoreControlGroupBody(configuration: EncoreUI13::ControlGroupStyleConfiguration(
            content: EncoreUI13::ControlGroupStyleConfiguration.Content(AnyView(content))
        ))
    }
}

extension ControlGroup where Content == EncoreUI13::ControlGroupStyleConfiguration.Content {
    public init(_ configuration: EncoreUI13::ControlGroupStyleConfiguration) {
        self.init(content: { configuration.content })
    }
}

extension View {
    public func controlGroupStyle<S: EncoreUI13::ControlGroupStyle>(_ style: S) -> some View {
        environment(\.encoreControlGroupStyle) { configuration in
            AnyView(style.makeBody(configuration: configuration))
        }
    }
}

// MARK: - Toolbar placements

public struct ToolbarItemPlacement {
    fileprivate enum Kind: UInt8 {
        case navigationBarLeading
        case navigationBarTrailing
    }

    fileprivate let kind: Kind

    fileprivate init(_ kind: Kind) {
        self.kind = kind
    }

    public static let navigationBarLeading = EncoreUI13::ToolbarItemPlacement(.navigationBarLeading)
    public static let navigationBarTrailing = EncoreUI13::ToolbarItemPlacement(.navigationBarTrailing)
}

// MARK: - Content shape kinds

public struct ContentShapeKinds: OptionSet, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let interaction = EncoreUI13::ContentShapeKinds(rawValue: 1 << 0)
}

// MARK: - Vertical edges

@frozen
public enum VerticalEdge: Int8 {
    case top = 0
    case bottom = 1
}
