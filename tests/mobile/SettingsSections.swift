// Build once with the system SDK and once with EncoreViews. ImageRenderer
// resolves the native section collection in a real SwiftUI update.
import SwiftUI

@main struct SettingsSections {
    @MainActor static func check<V: View>(_ view: V, _ expected: [[Int]]) {
        var observed = [[Int]]()
        func record(_ sections: SectionCollection) {
            observed = sections.map { [$0.header.count, $0.content.count, $0.footer.count] }
            precondition(Set(sections.map(\.id)).count == sections.count)
        }
        #if ENCORE_MOBILE
        let list = GroupSectionsOfContent(base: view) { sections in
            record(sections)
            return Text("Settings")
        }
        let rows = ForEach<ForEachSectionCollection<Text>, SectionConfiguration.ID, Text>(sections: view) { _ in Text("Settings") }
        let counts = rows.data.map { [$0.header.count, $0.content.count, $0.footer.count] }
        guard counts == expected else { print("ForEach", counts, "expected", expected); exit(1) }
        #else
        let list = Group(sections: view) { sections in
            let _ = record(sections)
            Text("Settings")
        }
        #endif
        _ = ImageRenderer(content: list).cgImage
        guard observed == expected else { print("Group", observed, "expected", expected); exit(1) }
    }

    @MainActor static func main() {
        let account = SwiftUI.Section { Text("Name"); Text("Email") } header: { Text("Account") } footer: { Text("Help") }
        let general = SwiftUI.Section("General") { Text("Language") }
        check(Group { account; general }, [[1, 2, 1], [1, 1, 0]])
        check(Group { Text("Start"); account; Text("A"); Text("B"); general; Text("End") },
              [[0, 1, 0], [1, 2, 1], [0, 2, 0], [1, 1, 0], [0, 1, 0]])
        check(Group { account; SwiftUI.Section { EmptyView() } }, [[1, 2, 1]])
        check(ForEach(0..<3) { _ in general }, Array(repeating: [1, 1, 0], count: 3))
        check(Group { Text("A"); Text("B") }, [[0, 2, 0]])
        check(EmptyView(), [])
        for expanded in [false, true] {
            check(Group {
                if expanded { account } else { general }
                if expanded { general }
            }, expanded ? [[1, 2, 1], [1, 1, 0]] : [[1, 1, 0]])
            let section = Section(isExpanded: .constant(expanded), content: { Text("Row") }, header: { Text("Header") })
            check(section, [[1, expanded ? 1 : 0, 0]])
        }
        // Verify visible content, including the two rows, not only the metadata.
        let colors = SwiftUI.Section {
            Color.red.frame(height: 13)
            Color.blue.frame(height: 17)
        } header: { Color.green.frame(height: 7) } footer: { Color.yellow.frame(height: 9) }
        func stack(_ sections: SectionCollection) -> some View {
            VStack(spacing: 0) {
                ForEach(sections) { section in
                    section.header
                    section.content
                    section.footer
                }
            }.frame(width: 40)
        }
        #if ENCORE_MOBILE
        let settings = GroupSectionsOfContent(base: colors, transform: stack)
        #else
        let settings = Group(sections: colors, transform: stack)
        #endif
        let image = ImageRenderer(content: settings).cgImage
        guard image?.height == 46, image?.width == 40 else { print("Missing settings rows"); exit(1) }
        print("Settings sections passed")
    }
}
