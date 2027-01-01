import SwiftUI
import UIKit

// listSectionSpacing is inlined: the app lays out both modifiers for the type it is given and has a function of the library fill them.
// iOS 16 has a private type of the same name, one byte in size. With that one, what SwiftUI took for a key path was left over in memory.
private struct Page<Content: View>: View {
    let content: Content
    var body: some View { content }
}

@main struct ListSpacing {
    @MainActor static func main() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        func rows() -> some View {
            List { Text(verbatim: "a"); Text(verbatim: "b") }.listStyle(.plain)
        }
        func all<T: UIView>(_ type: T.Type, in view: UIView) -> [T] { ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { all(type, in: $0) } }
        var wrong: Int32 = 0
        func verify(_ name: String, _ ok: Bool, _ seen: Any) { print(ok ? "ok" : "WRONG", name, seen); if !ok { wrong += 1 } }
        func show<V: View>(_ name: String, _ view: V) {
            for _ in 0..<8 {
                let host = UIHostingController(rootView: Page(content: view))
                window.rootViewController = host
                window.isHidden = false
                host.view.layoutIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                guard all(UICollectionView.self, in: host.view).first?.numberOfItems(inSection: 0) == 2 else { return verify(name, false, "no list") }
            }
            verify(name, true, "shown")
        }
        verify("Size of the type", MemoryLayout<ListSectionSpacing>.size >= MemoryLayout<CGFloat>.size, MemoryLayout<ListSectionSpacing>.size)
        show("Points", rows().listSectionSpacing(5))
        show("Custom", rows().listSectionSpacing(.custom(12)))
        show("Compact", rows().listSectionSpacing(.compact))
        show("Default", rows().listSectionSpacing(.default))
        show("Between other modifiers", rows().environment(\.defaultMinListRowHeight, 20).listSectionSpacing(5).foregroundStyle(.red).background(.blue))
        exit(wrong)
    }
}
