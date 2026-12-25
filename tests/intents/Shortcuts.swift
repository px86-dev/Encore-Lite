import AppIntents
import Foundation

// The shortcuts an app of iOS 17 and 18 describes at launch, with how a parameter is presented and pieces behind #available (RevenueCat, issue 24).
@available(iOS 18, macOS 15, *)
struct Project: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Project" }
    static var defaultQuery: Projects { Projects() }
    var id: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(id)") }
}
@available(iOS 18, macOS 15, *)
struct Projects: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [Project] { identifiers.map { Project(id: $0) } }
    func entities(matching string: String) async throws -> [Project] { [] }
    func suggestedEntities() async throws -> [Project] { [Project(id: "a")] }
}
@available(iOS 18, macOS 15, *)
struct Choices: DynamicOptionsProvider { func results() async throws -> [Project] { [Project(id: "b")] } }
@available(iOS 18, macOS 15, *)
struct Show: AppIntent, ProgressReportingIntent {
    static var title: LocalizedStringResource { "Show" }
    @Parameter(title: "Project") var project: Project
    func perform() async throws -> some IntentResult { .result() }
}
@available(iOS 18, macOS 15, *)
struct Many: AppIntent {
    static var title: LocalizedStringResource { "Many" }
    @Parameter(title: "Projects", size: [.systemSmall: 2, .systemMedium: 4]) var projects: [Project]
    func perform() async throws -> some IntentResult { .result() }
}
@available(iOS 18, macOS 15, *)
struct Provider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: Show(), phrases: ["Show \(\.$project) in \(.applicationName)"], shortTitle: "Show", systemImageName: "star",
                    parameterPresentation: ParameterPresentation(for: \.$project, summary: Summary("Show \(\.$project)"), optionsCollections: {
            OptionsCollection(Choices(), title: "Projects", systemImageName: "folder")
        }))
        if #available(iOS 18.2, macOS 15.2, *) { AppShortcut(intent: Many(), phrases: ["Many in \(.applicationName)"], shortTitle: "Many", systemImageName: "star") }
    }
}
@main struct Main {
    static func main() async {
        setbuf(stdout, nil)
        guard #available(iOS 18, macOS 15, *) else { return }
        let shortcuts = Provider.appShortcuts
        let intent = Show(), many = Many()
        intent.progress.totalUnitCount = 7
        let good = (1...2).contains(shortcuts.count) && Show().progress === intent.progress && intent.progress.totalUnitCount == 7
        withExtendedLifetime(many) {}
        Provider.updateAppShortcutParameters()
        print(shortcuts.count, "shortcuts;", good ? "Shortcuts passed" : "Shortcuts FAILED"); exit(good ? 0 : 1)
    }
}
