import SwiftUI

// Built for iOS 16.3, like Instagram: SwiftUI's inlined initializer asks for the version and gives Section three fields on iOS 16. With the
// layout of iOS 17 under it, the size it compares does not match and the app stops.
@main struct OlderSection {
    @MainActor static func main() {
        let text = Text(verbatim: "Sample")
        func check<P: View, C: View, F: View>(_ make: () -> Section<P, C, F>) -> Int {
            for _ in 0..<32 { withExtendedLifetime(AnyView(make())) {} }
            guard MemoryLayout<Section<P, C, F>>.size == MemoryLayout<(P, C, F)>.size else { print("Not the Section of iOS 16"); exit(2) }
            return 1
        }
        var kinds = 0
        kinds += check { Section { text } header: { text } footer: { text } }
        kinds += check { Section { text } header: { Optional(text) } footer: { VStack { text; text } } }
        kinds += check { Section { ForEach(0..<3) { Text(verbatim: String($0)) } } header: { EmptyView() } footer: { text } }
        kinds += check { Section(header: text) { text } }
        print("Older Section passed", kinds, "kinds")
    }
}
