// Controls and searching added after iOS 13, built from the SwiftUI and UIKit APIs that iOS 13.1 has.
import SwiftUI
import UIKit

// MARK: - Text editor

private struct EncoreTextEditorView: UIViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.text = text
        view.backgroundColor = .clear
        view.font = UIFont.preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.textContainerInset = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.text = $text
        // While marked text is active, UIKit owns the text; replacing it would end the IME composition.
        guard view.markedTextRange == nil, view.text != text else { return }
        view.text = text
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        func textViewDidChange(_ textView: UITextView) {
            // Commit only after the input method has finished composing the marked text.
            guard textView.markedTextRange == nil, text.wrappedValue != textView.text else { return }
            text.wrappedValue = textView.text
        }
    }
}

public struct TextEditor: View {
    private let text: Binding<String>

    public init(text: Binding<String>) {
        self.text = text
    }

    public var body: some View {
        EncoreTextEditorView(text: text)
    }
}

// MARK: - Search

public struct SearchFieldPlacement: Sendable {
    public struct NavigationBarDrawerDisplayMode: Sendable {
        fileprivate enum Kind: UInt8, Sendable {
            case automatic
            case always
        }

        fileprivate let kind: Kind

        fileprivate init(_ kind: Kind) {
            self.kind = kind
        }

        public static let automatic = NavigationBarDrawerDisplayMode(.automatic)
        public static let always = NavigationBarDrawerDisplayMode(.always)
    }

    fileprivate enum Kind: UInt8, Sendable {
        case automatic
        case toolbar
        case toolbarPrincipal
        case sidebar
        case navigationBarDrawer
    }

    fileprivate let kind: Kind

    fileprivate init(_ kind: Kind) {
        self.kind = kind
    }

    public static let automatic = SearchFieldPlacement(.automatic)
    public static let toolbar = SearchFieldPlacement(.toolbar)
    public static var toolbarPrincipal: EncoreUI13::SearchFieldPlacement { SearchFieldPlacement(.toolbarPrincipal) }
    public static var sidebar: EncoreUI13::SearchFieldPlacement { SearchFieldPlacement(.sidebar) }
    public static let navigationBarDrawer = SearchFieldPlacement(.navigationBarDrawer)
    public static func navigationBarDrawer(displayMode: NavigationBarDrawerDisplayMode) -> EncoreUI13::SearchFieldPlacement {
        SearchFieldPlacement(.navigationBarDrawer)
    }
}

public struct DismissSearchAction {
    private let action: () -> Void

    nonisolated init(action: @escaping () -> Void = {}) {
        self.action = action
    }

    @MainActor @preconcurrency
    public func callAsFunction() {
        action()
    }
}

private struct EncoreIsSearchingKey: EnvironmentKey {
    static var defaultValue: Bool { false }
}

private struct EncoreDismissSearchKey: EnvironmentKey {
    static var defaultValue: EncoreUI13::DismissSearchAction {
        EncoreUI13::DismissSearchAction()
    }
}

extension EnvironmentValues {
    public var isSearching: Bool {
        @_silgen_name("$s7SwiftUI17EnvironmentValuesV11isSearchingSbvg")
        get { self[EncoreIsSearchingKey.self] }
    }

    public var dismissSearch: EncoreUI13::DismissSearchAction {
        @_silgen_name("$s7SwiftUI17EnvironmentValuesV13dismissSearchAA07DismissF6ActionVvg")
        get { self[EncoreDismissSearchKey.self] }
    }

    fileprivate var encoreIsSearching: Bool {
        get { self[EncoreIsSearchingKey.self] }
        set { self[EncoreIsSearchingKey.self] = newValue }
    }

    fileprivate var encoreDismissSearch: EncoreUI13::DismissSearchAction {
        get { self[EncoreDismissSearchKey.self] }
        set { self[EncoreDismissSearchKey.self] = newValue }
    }
}

private struct EncoreSearchField: View {
    @Binding var text: String
    let prompt: Text?
    @Binding var isSearching: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            if text.isEmpty, let prompt = prompt {
                prompt
                    .foregroundColor(.gray)
                    .allowsHitTesting(false)
            }
            TextField(
                "",
                text: $text,
                onEditingChanged: { editing in
                    isSearching = editing
                },
                onCommit: {}
            )
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }
}

private struct EncoreSearchableContent<Content: View>: View {
    let content: Content
    let text: Binding<String>
    let placement: EncoreUI13::SearchFieldPlacement
    let prompt: Text?
    @State private var isSearching = false

    init(
        content: Content,
        text: Binding<String>,
        placement: EncoreUI13::SearchFieldPlacement,
        prompt: Text?
    ) {
        self.content = content
        self.text = text
        self.placement = placement
        self.prompt = prompt
    }

    var body: some View {
        // iOS 13 has no toolbar or navigation-bar search slot, so every placement falls back to the top of the content.
        VStack(alignment: .leading, spacing: 0) {
            EncoreSearchField(text: text, prompt: prompt, isSearching: $isSearching)
            content
        }
        .environment(\.encoreIsSearching, isSearching)
        .environment(\.encoreDismissSearch, EncoreUI13::DismissSearchAction {
            text.wrappedValue = ""
            isSearching = false
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder),
                to: nil,
                from: nil,
                for: nil
            )
        })
    }
}

extension View {
    public func searchable(
        text: Binding<String>,
        placement: EncoreUI13::SearchFieldPlacement = .automatic,
        prompt: Text? = nil
    ) -> some View {
        EncoreSearchableContent(content: self, text: text, placement: placement, prompt: prompt)
    }

    public func searchable(
        text: Binding<String>,
        placement: EncoreUI13::SearchFieldPlacement = .automatic,
        prompt: LocalizedStringKey
    ) -> some View {
        searchable(text: text, placement: placement, prompt: Text(prompt))
    }

    @_disfavoredOverload
    public func searchable<S: StringProtocol>(
        text: Binding<String>,
        placement: EncoreUI13::SearchFieldPlacement = .automatic,
        prompt: S
    ) -> some View {
        searchable(text: text, placement: placement, prompt: Text(prompt))
    }
}

// MARK: - Sections

extension Section where Parent == Text, Content: View, Footer == EmptyView {
    public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.init(header: Text(titleKey), content: content)
    }

    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content) {
        self.init(header: Text(title), content: content)
    }
}

// MARK: - Buttons

extension Button {
    public init(
        role: EncoreUI13::ButtonRole?,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) {
        self.init(action: action, label: label)
    }
}

// MARK: - Menus

public struct Menu<Label, Content>: View where Label: View, Content: View {
    private let label: Label
    private let content: Content
    private let primaryAction: (() -> Void)?
    @State private var isPresented = false

    public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
        self.label = label()
        self.content = content()
        self.primaryAction = nil
    }

    public init(
        @ViewBuilder content: () -> Content,
        @ViewBuilder label: () -> Label,
        primaryAction: @escaping () -> Void
    ) {
        self.label = label()
        self.content = content()
        self.primaryAction = primaryAction
    }

    public var body: some View {
        Button(action: {
            isPresented = true
        }) {
            label
        }
        .sheet(isPresented: $isPresented) {
            VStack(alignment: .leading, spacing: 8) {
                if let primaryAction = primaryAction {
                    Button(action: {
                        isPresented = false
                        primaryAction()
                    }) {
                        label
                    }
                }
                content.simultaneousGesture(TapGesture().onEnded { _ in
                    isPresented = false
                })
                Button("Cancel") {
                    isPresented = false
                }
            }
            .padding()
        }
    }
}

extension Menu {
    public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: () -> Content) where Label == Text {
        self.init(content: content, label: { Text(titleKey) })
    }

    @_disfavoredOverload
    public init<S>(_ title: S, @ViewBuilder content: () -> Content) where Label == Text, S: StringProtocol {
        self.init(content: content, label: { Text(title) })
    }

    public init(
        _ titleKey: LocalizedStringKey,
        @ViewBuilder content: () -> Content,
        primaryAction: @escaping () -> Void
    ) where Label == Text {
        self.init(content: content, label: { Text(titleKey) }, primaryAction: primaryAction)
    }

    @_disfavoredOverload
    public init<S>(
        _ title: S,
        @ViewBuilder content: () -> Content,
        primaryAction: @escaping () -> Void
    ) where Label == Text, S: StringProtocol {
        self.init(content: content, label: { Text(title) }, primaryAction: primaryAction)
    }
}

// MARK: - Button styles and border shapes

public struct BorderedProminentButtonStyle: PrimitiveButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        Button(configuration)
            .buttonStyle(EncoreBorderedProminentStyle())
    }
}

extension PrimitiveButtonStyle where Self == EncoreUI13::BorderedProminentButtonStyle {
    public static var borderedProminent: EncoreUI13::BorderedProminentButtonStyle {
        BorderedProminentButtonStyle()
    }
}

private struct EncoreBorderedProminentStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        EncoreBorderedProminentBody(label: configuration.label, isPressed: configuration.isPressed)
    }
}

private struct EncoreBorderedProminentBody: View {
    let label: ButtonStyleConfiguration.Label
    let isPressed: Bool
    @Environment(\._buttonBorderShape) private var borderShape

    var body: some View {
        label
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundColor(.white)
            .background(backgroundShape)
    }

    @ViewBuilder
    private var backgroundShape: some View {
        if borderShape == .capsule {
            Capsule()
                .fill(Color.accentColor)
                .opacity(isPressed ? 0.7 : 1)
        } else {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.accentColor)
                .opacity(isPressed ? 0.7 : 1)
        }
    }
}

public struct ButtonBorderShape: Equatable, Sendable {
    fileprivate enum Kind: Equatable, Sendable {
        case automatic
        case capsule
        case roundedRectangle
        case roundedRectangleRadius(CGFloat)
    }

    fileprivate let kind: Kind

    fileprivate init(_ kind: Kind) {
        self.kind = kind
    }

    public static let automatic = ButtonBorderShape(.automatic)
    public static let capsule = ButtonBorderShape(.capsule)
    public static let roundedRectangle = ButtonBorderShape(.roundedRectangle)
    public static func roundedRectangle(radius: CGFloat) -> EncoreUI13::ButtonBorderShape {
        ButtonBorderShape(.roundedRectangleRadius(radius))
    }
}

private struct EncoreButtonBorderShapeKey: EnvironmentKey {
    static var defaultValue: EncoreUI13::ButtonBorderShape { .automatic }
}

extension EnvironmentValues {
    @usableFromInline
    internal var _buttonBorderShape: EncoreUI13::ButtonBorderShape {
        @_silgen_name("$s7SwiftUI17EnvironmentValuesV18_buttonBorderShapeAA06ButtonfG0Vvg")
        get { self[EncoreButtonBorderShapeKey.self] }
        @_silgen_name("$s7SwiftUI17EnvironmentValuesV18_buttonBorderShapeAA06ButtonfG0Vvs")
        set { self[EncoreButtonBorderShapeKey.self] = newValue }
    }
}
