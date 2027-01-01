import SwiftUI
import UIKit

// Older navigation bars leave placement to .searchable, while .minimize
// maps cleanly to hidesSearchBarWhenScrolling on the enclosing view controller.
public struct SearchToolbarBehavior: Hashable, Sendable {
    fileprivate let collapsed: Bool
    public static var automatic: Self { Self(collapsed: false) }
    public static var minimize: Self { Self(collapsed: true) }
}

private final class EncoreSearchMinimizeView: UIView {
    var shouldMinimize = false
    private weak var changedItem: UINavigationItem?
    private var previous = false
    private func restore() {
        if let changedItem, changedItem.hidesSearchBarWhenScrolling {
            changedItem.hidesSearchBarWhenScrolling = previous
        }
        changedItem = nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { DispatchQueue.main.async { [weak self] in self?.apply() } }
        else { restore() }
    }

    func apply() {
        guard window != nil else { return }
        var responder: UIResponder? = next
        while let current = responder {
            if let vc = current as? UIViewController {
                let item = vc.navigationItem
                if changedItem !== item || !shouldMinimize { restore() }
                if shouldMinimize && changedItem == nil {
                    previous = item.hidesSearchBarWhenScrolling
                    changedItem = item
                    item.hidesSearchBarWhenScrolling = true
                }
                return
            }
            responder = current.next
        }
    }
}

private struct EncoreSearchMinimizeProbe: UIViewRepresentable {
    let collapsed: Bool
    nonisolated init(collapsed: Bool) { self.collapsed = collapsed }
    func makeUIView(context: Context) -> EncoreSearchMinimizeView {
        let view = EncoreSearchMinimizeView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }
    func updateUIView(_ view: EncoreSearchMinimizeView, context: Context) {
        view.shouldMinimize = collapsed
        DispatchQueue.main.async { view.apply() }
    }
}

extension View {
    public nonisolated func searchToolbarBehavior(_ behavior: SearchToolbarBehavior) -> some View {
        background(EncoreSearchMinimizeProbe(collapsed: behavior.collapsed).allowsHitTesting(false))
    }
}

extension ToolbarDefaultItemKind {
    // iOS 17 only exposes one constructible kind. Do not fabricate bits of
    // a resilient SwiftUI type. Resolve that ambiguous token in its host.
    public static var search: Self { .sidebarToggle }
}

// Reuse the app's searchable controller, including its result updater and
// cancellation handling. Find it from the toolbar's own controller hierarchy.
private final class SearchShortcut17: UIButton {
    enum Action {
        case search(UISearchController)
        case sidebar(UISplitViewController)
        case unavailable
    }
    private func resolve() -> Action {
        var responder: UIResponder? = next
        var split: UISplitViewController?
        var search: UISearchController?
        while let current = responder {
            if let vc = current as? UIViewController {
                split = split ?? (vc as? UISplitViewController) ?? vc.splitViewController
                let nav = (vc as? UINavigationController) ?? vc.navigationController
                search = search ?? vc.navigationItem.searchController ?? nav?.topViewController?.navigationItem.searchController
            }
            responder = current.next
        }
        if let search { return .search(search) }
        if let split, !split.isCollapsed { return .sidebar(split) }
        return .unavailable
    }
    var reportSidebar: ((Bool) -> Void)?
    private var icon: String?
    func refresh() {
        let symbol: String
        let title: String?
        switch resolve() {
        case .search(let search):
            symbol = "magnifyingglass"
            title = search.searchBar.searchTextField.accessibilityLabel ?? search.searchBar.placeholder
        case .sidebar(let split):
            symbol = "sidebar.left"
            title = split.displayModeButtonItem.accessibilityLabel ?? split.displayModeButtonItem.title
        case .unavailable:
            isEnabled = false
            if icon != nil {
                icon = nil
                setImage(nil, for: .normal)
                reportSidebar?(false)
            }
            return
        }
        if !isEnabled { isEnabled = true }
        if icon != symbol {
            icon = symbol
            reportSidebar?(symbol == "sidebar.left")
            setImage(UIImage(systemName: symbol), for: .normal)
        }
        let label = title ?? currentImage?.accessibilityLabel
        if accessibilityLabel != label { accessibilityLabel = label }
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        DispatchQueue.main.async { [weak self] in self?.refresh() }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        refresh()
    }
    @objc func beginSearch() {
        let search: UISearchController
        switch resolve() {
        case .unavailable: refresh(); return
        case .sidebar(let split):
            let item = split.displayModeButtonItem
            if let action = item.action {
                UIApplication.shared.sendAction(action, to: item.target, from: item, for: nil)
            }
            return
        case .search(let controller): search = controller
        }
        search.isActive = true
        DispatchQueue.main.async { [weak search] in
            if let search, search.isActive { search.searchBar.searchTextField.becomeFirstResponder() }
        }
    }
}

private struct ToolbarSearchShortcut17: UIViewRepresentable {
    @Binding var sidebar: Bool
    func makeUIView(context: Context) -> SearchShortcut17 {
        let button = SearchShortcut17(type: .system)
        button.reportSidebar = { [binding = $sidebar] value in
            DispatchQueue.main.async { binding.wrappedValue = value }
        }

        button.addTarget(button, action: #selector(SearchShortcut17.beginSearch), for: .touchUpInside)
        return button
    }
    func updateUIView(_ button: SearchShortcut17, context: Context) {
        DispatchQueue.main.async { [weak button] in button?.refresh() }
    }
}

private struct HostedDefaultItem17: View {
    let kind: ToolbarDefaultItemKind
    @State private var sidebar = false
    var body: some View {
        // Only suppress the native item when our replacement can perform
        // the sidebar action. Search must leave the existing sidebar alone.
        ToolbarSearchShortcut17(sidebar: $sidebar)
            .frame(minWidth: 44, minHeight: 44)
            .toolbar(removing: sidebar ? kind : nil)
    }
}

public struct DefaultToolbarItem: ToolbarContent {
    private let kind: ToolbarDefaultItemKind
    private let placement: ToolbarItemPlacement

    public nonisolated init(kind: ToolbarDefaultItemKind, placement: ToolbarItemPlacement = .automatic) {
        self.kind = kind
        self.placement = placement
    }

    public var body: some ToolbarContent {
        ToolbarItem(placement: placement) { HostedDefaultItem17(kind: kind) }
    }
}
