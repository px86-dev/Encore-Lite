// What iOS 17 lets an app say about its shortcuts and their parameters. Built with -module-abi-name AppIntents.
// iOS 16 has no place for how a parameter is presented, so a shortcut is registered without that. The app builds these values at launch
// (RevenueCat, issue 24): without the types it ends there.
import AppIntents
import Foundation

// MARK: - How a parameter is presented

public struct AppShortcutParameterPresentationSummaryString<Intent, Value, Parameter, ParameterKeyPath>: ExpressibleByStringInterpolation
    where Intent: AppIntent, Value: _IntentValue, Value: Sendable, Parameter: IntentParameter<Value>, ParameterKeyPath: KeyPath<Intent, Parameter> {
    public init(_ value: String) {}
    public init(stringLiteral value: String) {}
    public init(stringInterpolation: StringInterpolation) {}
    public struct StringInterpolation: StringInterpolationProtocol {
        public init(literalCapacity: Int, interpolationCount: Int) {}
        public mutating func appendLiteral(_ literal: String) {}
        public mutating func appendInterpolation(_ subject: ParameterKeyPath) {}
    }
}

public struct AppShortcutParameterPresentationSummary<Intent, Value, Parameter, ParameterKeyPath>
    where Intent: AppIntent, Value: _IntentValue, Value: Sendable, Parameter: IntentParameter<Value>, ParameterKeyPath: KeyPath<Intent, Parameter> {
    public init(_ summaryString: AppShortcutParameterPresentationSummaryString<Intent, Value, Parameter, ParameterKeyPath>, table: StaticString? = nil) {}
}

public protocol AppShortcutOptionsCollectionProtocol {
    associatedtype Provider: DynamicOptionsProvider
    var dynamicOptionsProvider: Provider { get }
    var title: LocalizedStringResource { get }
    var systemImageName: String? { get }
}

public struct AppShortcutOptionsCollection<Provider: DynamicOptionsProvider>: AppShortcutOptionsCollectionProtocol {
    public let dynamicOptionsProvider: Provider
    public let title: LocalizedStringResource
    public let systemImageName: String?
    public init(_ dynamicOptionsProvider: Provider, title: LocalizedStringResource, systemImageName: String? = nil) {
        (self.dynamicOptionsProvider, self.title, self.systemImageName) = (dynamicOptionsProvider, title, systemImageName)
    }
}

public protocol AppShortcutOptionsCollectionSpecification<Value>: Sendable, Sequence where Element == any AppShortcutOptionsCollectionProtocol {
    associatedtype Value: _IntentValue
}

struct EncoreOptionsCollections<Value: _IntentValue>: AppShortcutOptionsCollectionSpecification, @unchecked Sendable {
    let collections: [any AppShortcutOptionsCollectionProtocol]
    func makeIterator() -> IndexingIterator<[any AppShortcutOptionsCollectionProtocol]> { collections.makeIterator() }
}

public enum AppShortcutOptionsCollectionSpecificationBuilder<Value: _IntentValue> {
    public static func buildBlock<C0: AppShortcutOptionsCollectionProtocol>(_ c0: C0) -> some AppShortcutOptionsCollectionSpecification<Value> {
        EncoreOptionsCollections<Value>(collections: [c0])
    }
}

public struct AppShortcutParameterPresentation<Intent, Value, Parameter, ParameterKeyPath>
    where Intent: AppIntent, Value: _IntentValue, Value: Sendable, Parameter: IntentParameter<Value>, ParameterKeyPath: KeyPath<Intent, Parameter> {
    public init(for keyPath: ParameterKeyPath,
                summary: AppShortcutParameterPresentationSummary<Intent, Value, Parameter, ParameterKeyPath>,
                optionsCollections: () -> some AppShortcutOptionsCollectionSpecification<Value.UnwrappedType>) {}
}

extension AppShortcut {
    @_silgen_name("$s10AppIntents0A8ShortcutV6intent7phrases10shortTitle15systemImageName21parameterPresentationACx_SayAA0aC6PhraseVyxGG10Foundation23LocalizedStringResourceVSSYtAA0ac9ParameterL0Vyxq_q0_q1_GtcAA0A6IntentRzAA01_S5ValueR_s8SendableR_AA0sR0Cyq_GRb0_s7KeyPathCyxq0_GRb1_r2_lufC")
    public init<Intent, Value, Parameter, ParameterKeyPath>(
        encoreIntent intent: Intent, phrases: [AppShortcutPhrase<Intent>], shortTitle: LocalizedStringResource, systemImageName: String,
        parameterPresentation: AppShortcutParameterPresentation<Intent, Value, Parameter, ParameterKeyPath>)
        where Intent: AppIntent, Value: _IntentValue, Value: Sendable, Parameter: IntentParameter<Value>, ParameterKeyPath: KeyPath<Intent, Parameter> {
        self.init(intent: intent, phrases: phrases, shortTitle: Optional(shortTitle), systemImageName: nil)
    }
}

// MARK: - Shortcuts behind #available

public struct LimitedAvailabilityAppShortcuts {
    public let appShortcuts: [AppShortcut]
}

// Apple's result and argument are existentials of marker protocols, which look like Any.
extension AppShortcutsBuilder {
    @_silgen_name("$s10AppIntents0A16ShortcutsBuilderO24buildLimitedAvailabilityyAA01_aC13ContentMarker_AA01_fgachI0pSayAA0A8ShortcutVGFZ")
    public static func encoreLimited(_ components: [AppShortcut]) -> Any { LimitedAvailabilityAppShortcuts(appShortcuts: components) }

    @_silgen_name("$s10AppIntents0A16ShortcutsBuilderO13buildOptionalySayAA0A8ShortcutVGAA01_aC13ContentMarker_AA020_LimitedAvailabilityachI0pSgFZ")
    public static func encoreOptional(_ component: Any?) -> [AppShortcut] { (component as? LimitedAvailabilityAppShortcuts)?.appShortcuts ?? [] }
}

// MARK: - Progress

public protocol ProgressReportingIntent: AppIntent {}

private final class EncoreProgresses: @unchecked Sendable {
    static let shared = EncoreProgresses()
    private let lock = NSLock()
    private var all: [ObjectIdentifier: Progress] = [:]
    func progress(of intent: Any.Type) -> Progress {
        lock.lock(); defer { lock.unlock() }
        if let known = all[ObjectIdentifier(intent)], !known.isFinished { return known }
        let made = Progress(totalUnitCount: 100); all[ObjectIdentifier(intent)] = made
        return made
    }
}
extension ProgressReportingIntent {
    // Nobody shows it here. An intent reads it again for every step, so it stays the same until it has ended.
    public var progress: Progress { EncoreProgresses.shared.progress(of: Self.self) }
}

// MARK: - How many entities a widget takes

public struct IntentCollectionSize: ExpressibleByIntegerLiteral, Equatable {
    let min, max: Int
    public init(min: Int, max: Int) { (self.min, self.max) = (min, max) }
    public init(exactly: Int) { self.init(min: exactly, max: exactly) }
    public init(integerLiteral value: Int) { self.init(exactly: value) }
}

public enum IntentWidgetFamily: Hashable, Sendable {
    case systemSmall, systemMedium, systemLarge, systemExtraLarge, systemExtraLargePortrait
    case accessoryCorner, accessoryCircular, accessoryRectangular, accessoryInline
}

extension IntentParameter where Value.ValueType: AppEntity {
    @_silgen_name("$s10AppIntents15IntentParameterCA2A0A6Entity9ValueTypeRpzrlE5title11description7default07requestF6Dialog0k14DisambiguationL023inputConnectionBehaviorACyxG10Foundation23LocalizedStringResourceV_APSg09UnwrappedG0QzSgYtAA0cL0VSgAwA05InputoP0OYttcfC")
    fileprivate convenience init(ios16Title: LocalizedStringResource, description: LocalizedStringResource?, default: Value.UnwrappedType?,
                                 requestValueDialog: IntentDialog?, requestDisambiguationDialog: IntentDialog?,
                                 inputConnectionBehavior: InputConnectionBehavior)
}
// iOS 16 takes any number.
extension IntentParameter where Value.UnwrappedType: Collection, Value.ValueType: AppEntity {
    @_silgen_name("$s10AppIntents15IntentParameterCAASl13UnwrappedTypeRpzAA0A6Entity05ValueF0RpzrlE5title11description7default4size23inputConnectionBehaviorACyxG10Foundation23LocalizedStringResourceV_AQSgAESgSDyAA0C12WidgetFamilyOAA0C14CollectionSizeVGAA05InputnO0OYttcfC")
    public convenience init(encoreTitle title: LocalizedStringResource, description: LocalizedStringResource?, defaultValue: Value.UnwrappedType?,
                            sizes: [IntentWidgetFamily: IntentCollectionSize], inputConnectionBehavior: InputConnectionBehavior) {
        self.init(ios16Title: title, description: description, default: defaultValue, requestValueDialog: nil, requestDisambiguationDialog: nil,
                  inputConnectionBehavior: inputConnectionBehavior)
    }
}
