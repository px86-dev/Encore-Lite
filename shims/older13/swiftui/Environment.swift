// SwiftUI environment and presentation types that iOS 13 lacks, built on the APIs it has.
import SwiftUI
import UIKit

// MARK: - Dismissal

public struct DismissAction {
    private let action: () -> Void

    nonisolated init(action: @escaping () -> Void) {
        self.action = action
    }

    @MainActor @preconcurrency
    public func callAsFunction() {
        action()
    }
}

extension EnvironmentValues {
    public var dismiss: EncoreUI13::DismissAction {
        let mode = presentationMode
        return EncoreUI13::DismissAction {
            mode.wrappedValue.dismiss()
        }
    }

    public var isPresented: Bool {
        presentationMode.wrappedValue.isPresented
    }
}

// MARK: - Opening URLs

public struct OpenURLAction {
    public struct Result: Sendable {
        fileprivate enum Kind: Sendable {
            case handled
            case discarded
            case system
            case url(URL)
        }

        fileprivate let kind: Kind

        public static let handled = Result(kind: .handled)
        public static let discarded = Result(kind: .discarded)
        public static let systemAction = Result(kind: .system)
        public static func systemAction(_ url: URL) -> Result {
            Result(kind: .url(url))
        }
    }

    private let handler: ((URL) -> Result)?

    nonisolated fileprivate init(system: Void) {
        handler = nil
    }

    nonisolated public init(handler: @escaping (URL) -> Result) {
        self.handler = handler
    }

    @MainActor @preconcurrency
    public func callAsFunction(_ url: URL) {
        perform(url, completion: nil)
    }

    @MainActor @preconcurrency
    public func callAsFunction(_ url: URL, completion: @escaping (Bool) -> Void) {
        perform(url, completion: completion)
    }

    @MainActor
    private func perform(_ url: URL, completion: ((Bool) -> Void)?) {
        guard let handler else {
            open(url, completion: completion)
            return
        }
        switch handler(url).kind {
        case .handled:
            completion?(true)
        case .discarded:
            completion?(false)
        case .system:
            open(url, completion: completion)
        case .url(let target):
            open(target, completion: completion)
        }
    }

    private func open(_ url: URL, completion: ((Bool) -> Void)?) {
        DispatchQueue.main.async {
            UIApplication.shared.open(url, options: [:]) { success in completion?(success) }
        }
    }
}

private struct EncoreUI13OpenURLKey: EnvironmentKey {
    static var defaultValue: EncoreUI13::OpenURLAction {
        EncoreUI13::OpenURLAction(system: ())
    }
}

extension EnvironmentValues {
    @MainActor @preconcurrency
    public var openURL: EncoreUI13::OpenURLAction {
        get { self[EncoreUI13OpenURLKey.self] }
        set { self[EncoreUI13OpenURLKey.self] = newValue }
    }
}

// MARK: - Scene phase

public enum ScenePhase: Comparable, Hashable, Sendable {
    case background
    case inactive
    case active

    private var order: Int {
        switch self {
        case .background: return 0
        case .inactive: return 1
        case .active: return 2
        }
    }

    public static func < (a: EncoreUI13::ScenePhase, b: EncoreUI13::ScenePhase) -> Bool {
        a.order < b.order
    }
}

@MainActor
private func encoreUI13ForegroundWindowScene() -> UIWindowScene? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    return scenes.first { $0.activationState == .foregroundActive }
        ?? scenes.first { $0.activationState == .foregroundInactive }
        ?? scenes.first
}

@MainActor
private func encoreUI13CurrentScenePhase() -> EncoreUI13::ScenePhase {
    guard let state = encoreUI13ForegroundWindowScene()?.activationState else { return .background }
    switch state {
    case .foregroundActive:
        return .active
    case .foregroundInactive:
        return .inactive
    case .background, .unattached:
        return .background
    @unknown default:
        return .background
    }
}

private struct EncoreUI13ScenePhaseKey: EnvironmentKey {
    static var defaultValue: EncoreUI13::ScenePhase? { nil }
}

extension EnvironmentValues {
    @MainActor
    public var scenePhase: EncoreUI13::ScenePhase {
        get { self[EncoreUI13ScenePhaseKey.self] ?? encoreUI13CurrentScenePhase() }
        set { self[EncoreUI13ScenePhaseKey.self] = newValue }
    }

    @MainActor
    public var sceneSession: UISceneSession? {
        encoreUI13ForegroundWindowScene()?.session
    }
}

// MARK: - Visibility

@frozen
public enum Visibility: Hashable, CaseIterable, Sendable {
    case automatic
    case visible
    case hidden
}

// MARK: - Keyboard shortcuts and button roles

public struct KeyEquivalent: Hashable, Sendable {
    public var character: Character

    public init(_ character: Character) {
        self.character = character
    }

    public static let upArrow = KeyEquivalent("\u{F700}")
    public static let downArrow = KeyEquivalent("\u{F701}")
    public static let leftArrow = KeyEquivalent("\u{F702}")
    public static let rightArrow = KeyEquivalent("\u{F703}")
    public static let escape = KeyEquivalent("\u{1B}")
    public static let delete = KeyEquivalent("\u{7F}")
    public static let deleteForward = KeyEquivalent("\u{F728}")
    public static let home = KeyEquivalent("\u{F729}")
    public static let end = KeyEquivalent("\u{F72B}")
    public static let pageUp = KeyEquivalent("\u{F72C}")
    public static let pageDown = KeyEquivalent("\u{F72D}")
    public static let clear = KeyEquivalent("\u{F739}")
    public static let tab = KeyEquivalent("\t")
    public static let space = KeyEquivalent(" ")
    public static let `return` = KeyEquivalent("\r")
}

extension EncoreUI13::KeyEquivalent: ExpressibleByExtendedGraphemeClusterLiteral {
    public init(extendedGraphemeClusterLiteral value: Character) {
        self.init(value)
    }

    public init(unicodeScalarLiteral value: Character) {
        self.init(value)
    }

    public typealias ExtendedGraphemeClusterLiteralType = Character
    public typealias UnicodeScalarLiteralType = Character
}

public struct ButtonRole: Equatable, Sendable {
    private enum Kind: UInt8, Sendable {
        case destructive
        case cancel
    }

    private let kind: Kind

    public static let destructive = ButtonRole(kind: .destructive)
    public static let cancel = ButtonRole(kind: .cancel)
}

// MARK: - Safe areas

@frozen
// Preserve the SDK’s single-word layout. Synthesizing OptionSet here crashes
// Swift IRGen when the overlay shares SwiftUI’s ABI module name.
public struct SafeAreaRegions: Sendable {
    public let rawValue: UInt

    @inlinable
    public init(rawValue: UInt) {
        self.rawValue = rawValue
    }

    public static let container = SafeAreaRegions(rawValue: 1 << 0)
    public static let keyboard = SafeAreaRegions(rawValue: 1 << 1)
    public static let all = SafeAreaRegions(rawValue: UInt.max)
}

extension View {
    nonisolated public func ignoresSafeArea(
        _ regions: EncoreUI13::SafeAreaRegions = .all,
        edges: Edge.Set = .all
    ) -> some View {
        edgesIgnoringSafeArea(regions.rawValue & SafeAreaRegions.container.rawValue != 0 ? edges : [])
    }
}

// MARK: - Redaction

public struct RedactionReasons: OptionSet, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let placeholder = RedactionReasons(rawValue: 1 << 0)
    public static let privacy = RedactionReasons(rawValue: 1 << 1)
}

private struct EncoreUI13RedactionModifier: ViewModifier {
    let reason: EncoreUI13::RedactionReasons

    @ViewBuilder
    func body(content: Content) -> some View {
        if reason.contains(.privacy) {
            content
                .hidden()
                .accessibility(hidden: true)
        } else if reason.contains(.placeholder) {
            content
                .blur(radius: 4)
                .opacity(0.5)
        } else {
            content
        }
    }
}

extension View {
    nonisolated public func redacted(reason: EncoreUI13::RedactionReasons) -> some View {
        modifier(EncoreUI13RedactionModifier(reason: reason))
    }
}

// MARK: - Fonts and colors

extension Font {
    public static let title2: Font = .system(size: 22, weight: .regular, design: .default)
    public static let title3: Font = .system(size: 20, weight: .regular, design: .default)
}

extension Color {
    public init(uiColor: UIColor) {
        self.init(uiColor)
    }
}
