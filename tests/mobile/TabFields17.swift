import SwiftUI
import Observation

private final class Account: ObservableObject {
    let name: String
    init(_ name: String) { self.name = name }
}

@Observable private final class Settings {
    var suffix = "!"
}

private struct Leaf: EncoreSwiftUIMissing::TabContent {
    typealias TabValue = Int
    var label: String
    var _identifiedView: Text { Text(verbatim: label) }
    var body: Leaf { self }
}

private final class Readout {
    var values: [String] = []
}

// Intentionally not a View. The custom TabContent adaptor must register the
// property wrappers at their actual offsets, skipping ordinary stored fields.
private struct Page: EncoreSwiftUIMissing::TabContent {
    typealias TabValue = Int
    let prefix: String
    @EnvironmentObject private var account: Account
    let log: Readout
    @Environment(\.locale) private var locale
    @Environment(Settings.self) private var settings
    @State private var index = 3

    init(prefix: String, log: Readout) {
        self.prefix = prefix
        self.log = log
    }
    var body: Leaf {
        let label = "\(prefix)/\(account.name)/\(locale.identifier)/\(index)\(settings.suffix)"
        log.values.append(label)
        return Leaf(label: label)
    }
}

@main struct TabFields17Test {
    @MainActor static func main() {
        for name in ["first", "second"] {
            let log = Readout()
            let page = Page(prefix: "tab", log: log)
            let root = page._identifiedView
                .environmentObject(Account(name))
                .environment(\.locale, Locale(identifier: "fr_CA"))
                .environment(Settings())
            let renderer = ImageRenderer(content: root)
            precondition(renderer.cgImage != nil)
            precondition(log.values.last == "tab/\(name)/fr_CA/3!")
        }
        print("Verified custom TabContent reads its own injected objects, locale and state")
    }
}
