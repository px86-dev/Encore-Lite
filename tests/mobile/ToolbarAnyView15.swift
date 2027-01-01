// Link with Ios15ToolbarBridge.swift, Ios16Conditional.swift and SettledValue.c on iOS 15.
// Putting the modifier directly inside AnyView forces the toolbar to be made during
// AnyViewContainer.updateValue. An eager read of the erased child reenters that update.
import SwiftUI
import UIKit

@main private struct ToolbarAnyView15 {
    @MainActor static func check<V: View>(_ screen: V) {
        let host = UIHostingController(rootView: screen)
        host.view.frame = CGRect(x: 0, y: 0, width: 310, height: 460)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        let size = host.sizeThatFits(in: host.view.bounds.size)
        precondition(size.width > 0 && size.height > 0)
    }

    @MainActor static func main() {
        let screen = Text("Content").toolbar {
            EncoreToolbarOptional.some(ToolbarItem(placement: .navigationBarTrailing) { Text("Ship") })
        }
        check(screen)
        check(AnyView(screen))
        check(AnyView(Text("Content").toolbar {
            EncoreToolbarOptional<ToolbarItem<Void, Text>>.none
        }))
        check(AnyView(Text("Content").toolbar { ToolbarItem { Text("Ship") } }))
        check(NavigationView { AnyView(screen) }.navigationViewStyle(.stack))
        print("AnyView toolbar passed")
    }
}
