// Windows, safe-area layout and hover backports on iOS 13.1.
// Swift 5, module EncoreUI13 with module-abi-name SwiftUI (-enable-library-evolution).
import SwiftUI
import UIKit

// MARK: - Windows

// iOS 13.1 has UIWindowScene and UIHostingController but no SwiftUI Scene graph.
// WindowGroup is only a value holding the content; the caller presents the window.
public struct WindowGroup<Content: View> {
    private let id: String?
    private let title: Text?
    private let content: Content

    public init(id: String, @ViewBuilder content: () -> Content) {
        self.id = id
        self.title = nil
        self.content = content()
    }

    public init(@ViewBuilder content: () -> Content) {
        self.id = nil
        self.title = nil
        self.content = content()
    }

    public init(_ title: Text, id: String, @ViewBuilder content: () -> Content) {
        self.id = id
        self.title = title
        self.content = content()
    }

    public init(_ title: Text, @ViewBuilder content: () -> Content) {
        self.id = nil
        self.title = title
        self.content = content()
    }

    @MainActor
    public func makeHostingController() -> UIHostingController<Content> {
        UIHostingController(rootView: content)
    }

    @MainActor
    public func makeWindow(in scene: UIWindowScene) -> UIWindow {
        let window = UIWindow(windowScene: scene)
        window.rootViewController = makeHostingController()
        return window
    }
}

// MARK: - Safe area insets

extension View {
    // iOS 13 has no safe-area inset modifier; padding is the documented approximation.
    @MainActor @preconcurrency
    public func _safeAreaInsets(_ insets: EdgeInsets) -> some View {
        padding(insets)
    }
}

// MARK: - Hover effects

public struct HoverEffect {
    fileprivate enum Kind {
        case automatic
        case lift
        case highlight
    }

    fileprivate let kind: Kind

    fileprivate init(_ kind: Kind) {
        self.kind = kind
    }

    public static var automatic: HoverEffect { HoverEffect(.automatic) }
    public static var lift: HoverEffect { HoverEffect(.lift) }
    public static var highlight: HoverEffect { HoverEffect(.highlight) }
}

private struct EncoreHoverEffectModifier: ViewModifier {
    let effect: EncoreUI13::HoverEffect
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .modifier(EncoreHoverFeedback(effect: effect, isHovering: isHovering))
            .background(
                EncoreHoverTracker(isHovering: $isHovering)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibility(hidden: true)
            )
    }
}

private struct EncoreHoverFeedback: ViewModifier {
    let effect: EncoreUI13::HoverEffect
    let isHovering: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        switch effect.kind {
        case .automatic:
            content.brightness(isHovering ? 0.05 : 0)
        case .lift:
            content
                .scaleEffect(isHovering ? 1.03 : 1)
                .shadow(
                    color: Color.black.opacity(isHovering ? 0.2 : 0),
                    radius: isHovering ? 6 : 0,
                    x: 0,
                    y: isHovering ? 3 : 0
                )
        case .highlight:
            content.brightness(isHovering ? 0.1 : 0)
        }
    }
}

// SwiftUI's onHover starts in iOS 13.4, so iOS 13.1 uses UIHoverGestureRecognizer
// (iOS 13.0). The tracker sits behind the content and its recognizer neither cancels
// nor delays touches, so the content keeps receiving hits normally.
private struct EncoreHoverTracker: UIViewRepresentable {
    @Binding var isHovering: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(isHovering: $isHovering)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isAccessibilityElement = false

        let recognizer = UIHoverGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.hovered(_:))
        )
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesBegan = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = context.coordinator
        view.addGestureRecognizer(recognizer)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.isHovering = $isHovering
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isHovering: Binding<Bool>

        init(isHovering: Binding<Bool>) {
            self.isHovering = isHovering
        }

        @objc func hovered(_ recognizer: UIHoverGestureRecognizer) {
            switch recognizer.state {
            case .began, .changed:
                if !isHovering.wrappedValue { isHovering.wrappedValue = true }
            case .ended, .cancelled, .failed:
                if isHovering.wrappedValue { isHovering.wrappedValue = false }
            default:
                break
            }
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}

extension View {
    nonisolated public func hoverEffect(_ effect: EncoreUI13::HoverEffect = .automatic) -> some View {
        modifier(EncoreHoverEffectModifier(effect: effect))
    }
}
