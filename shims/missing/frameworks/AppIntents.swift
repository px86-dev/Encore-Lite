// AppIntents declarations added after iOS 16, built on iOS 16's AppIntents.
// Built with -module-abi-name AppIntents. shims/intents has the earlier set,
// including the IndexedEntity and AssistantSchemaIntent protocols themselves.
import AppIntents
import CoreSpotlight
import Foundation
import UniformTypeIdentifiers

// MARK: - EntityProperty()

// iOS 16 needs a title; Apple derives it from metadata iOS 16 does not have.
extension EntityProperty where Value.ValueType: AppEnum {
    public convenience init() { self.init(title: "") }
}
extension EntityProperty where Value.ValueType: AppEntity {
    public convenience init() { self.init(title: "") }
}
extension EntityProperty where Value.ValueType == IntentFile {
    public convenience init() { self.init(title: "") }
}
extension EntityProperty where Value.ValueType == AttributedString {
    public convenience init() { self.init(title: "") }
}
extension EntityProperty where Value.ValueType == Date {
    public convenience init() { self.init(title: "") }
}
extension EntityProperty where Value.ValueType == String {
    public convenience init() { self.init(title: "") }
}
extension EntityProperty where Value.ValueType == Bool {
    public convenience init() { self.init(title: "") }
}

// MARK: - IntentParameter without a title

// The private declarations are iOS 16's own initializers, whose Swift source
// form demands compile-time constants.
extension IntentParameter where Value.ValueType == Date {
    // iOS 16 has no default value for dates.
    @_silgen_name("$s10AppIntents15IntentParameterCAA10Foundation4DateV9ValueTypeRtzrlE5title11description4kind07requestG6Dialog23inputConnectionBehaviorACyxGAD23LocalizedStringResourceV_APSgAC0F4KindOyx_GYtAA0cM0VSgAA05InputoP0OYttcfC")
    private convenience init(ios16Title: LocalizedStringResource, description: LocalizedStringResource?,
                             kind: DateKind, requestValueDialog: IntentDialog?,
                             inputConnectionBehavior: InputConnectionBehavior)

    @_silgen_name("$s10AppIntents15IntentParameterCAA10Foundation4DateV9ValueTypeRtzrlE11description7default4kind07requestG6Dialog23inputConnectionBehaviorACyxGAD23LocalizedStringResourceVSg_09UnwrappedH0QzSgAC0F4KindOyx_GYtAA0cM0VSgAA05InputoP0OYttcfC")
    public convenience init(encoreDescription description: LocalizedStringResource?,
                            defaultValue: Value.UnwrappedType?, kind: DateKind,
                            requestValueDialog: IntentDialog?, inputConnectionBehavior: InputConnectionBehavior) {
        self.init(ios16Title: "", description: description, kind: kind,
                  requestValueDialog: requestValueDialog, inputConnectionBehavior: inputConnectionBehavior)
    }
}

extension IntentParameter where Value.ValueType == String {
    @_silgen_name("$s10AppIntents15IntentParameterCAASS9ValueTypeRtzrlE5title11description7default12inputOptions07requestE6Dialog0J18ConnectionBehaviorACyxG10Foundation23LocalizedStringResourceV_AOSg09UnwrappedF0QzSgYtSSAAE0c5InputK0VSgAA0cM0VSgAA0unO0OYttcfC")
    private convenience init(ios16Title: LocalizedStringResource, description: LocalizedStringResource?, default: Value.UnwrappedType?,
                             inputOptions: String.IntentInputOptions?, requestValueDialog: IntentDialog?, inputConnectionBehavior: InputConnectionBehavior)

    @_silgen_name("$s10AppIntents15IntentParameterCAASS9ValueTypeRtzrlE11description7default12inputOptions07requestE6Dialog0I18ConnectionBehaviorACyxG10Foundation23LocalizedStringResourceVSg_09UnwrappedF0QzSgYtSSAAE0c5InputJ0VSgAA0cL0VSgAA0tmN0OYttcfC")
    public convenience init(encoreDescription description: LocalizedStringResource?, default value: Value.UnwrappedType?,
                            inputOptions: String.IntentInputOptions?, requestValueDialog: IntentDialog?, inputConnectionBehavior: InputConnectionBehavior) {
        self.init(ios16Title: "", description: description, default: value, inputOptions: inputOptions,
                  requestValueDialog: requestValueDialog, inputConnectionBehavior: inputConnectionBehavior)
    }
}

extension IntentParameter where Value.ValueType == AttributedString {
    @_silgen_name("$s10AppIntents15IntentParameterCAA10Foundation16AttributedStringV9ValueTypeRtzrlE5title11description7default07requestH6Dialog23inputConnectionBehaviorACyxGAD09LocalizedG8ResourceV_APSg09UnwrappedI0QzSgYtAA0cN0VSgAA05InputpQ0OYttcfC")
    private convenience init(ios16Title: LocalizedStringResource, description: LocalizedStringResource?,
                             default: Value.UnwrappedType?, requestValueDialog: IntentDialog?,
                             inputConnectionBehavior: InputConnectionBehavior)

    @_silgen_name("$s10AppIntents15IntentParameterCAA10Foundation16AttributedStringV9ValueTypeRtzrlE11description7default07requestH6Dialog23inputConnectionBehaviorACyxGAD09LocalizedG8ResourceVSg_09UnwrappedI0QzSgYtAA0cM0VSgAA05InputoP0OYttcfC")
    public convenience init(encoreDescription description: LocalizedStringResource?,
                            defaultValue: Value.UnwrappedType?, requestValueDialog: IntentDialog?,
                            inputConnectionBehavior: InputConnectionBehavior) {
        self.init(ios16Title: "", description: description, default: defaultValue,
                  requestValueDialog: requestValueDialog, inputConnectionBehavior: inputConnectionBehavior)
    }
}

extension IntentParameter where Value.ValueType == URL {
    @_silgen_name("$s10AppIntents15IntentParameterCAA10Foundation3URLV9ValueTypeRtzrlE5title11description7default07requestG6Dialog23inputConnectionBehaviorACyxGAD23LocalizedStringResourceV_APSg09UnwrappedH0QzSgAA0cM0VSgAA05InputoP0OYttcfC")
    private convenience init(ios16Title: LocalizedStringResource, description: LocalizedStringResource?,
                             default: Value.UnwrappedType?, requestValueDialog: IntentDialog?,
                             inputConnectionBehavior: InputConnectionBehavior)

    @_silgen_name("$s10AppIntents15IntentParameterCAA10Foundation3URLV9ValueTypeRtzrlE11description7default07requestG6Dialog23inputConnectionBehaviorACyxGAD23LocalizedStringResourceVSg_09UnwrappedH0QzSgAA0cL0VSgAA05InputnO0OYttcfC")
    public convenience init(encoreDescription description: LocalizedStringResource?,
                            defaultValue: Value.UnwrappedType?, requestValueDialog: IntentDialog?,
                            inputConnectionBehavior: InputConnectionBehavior) {
        self.init(ios16Title: "", description: description, default: defaultValue,
                  requestValueDialog: requestValueDialog, inputConnectionBehavior: inputConnectionBehavior)
    }
}

extension IntentParameter where Value.ValueType == IntentFile {
    @_silgen_name("$s10AppIntents15IntentParameterCA2A0C4FileV9ValueTypeRtzrlE5title11description7default09supportedG11Identifiers07requestF6Dialog23inputConnectionBehaviorACyxG10Foundation23LocalizedStringResourceV_AQSg09UnwrappedG0QzSgYtSaySSGYtAA0cN0VSgAA05InputpQ0OYttcfC")
    private convenience init(ios16Title: LocalizedStringResource, description: LocalizedStringResource?,
                             default: Value.UnwrappedType?, supportedTypeIdentifiers: [String],
                             requestValueDialog: IntentDialog?, inputConnectionBehavior: InputConnectionBehavior)

    @_silgen_name("$s10AppIntents15IntentParameterCA2A0C4FileV9ValueTypeRtzrlE11description7default21supportedContentTypes07requestF6Dialog23inputConnectionBehaviorACyxG10Foundation23LocalizedStringResourceVSg_09UnwrappedG0QzSgSay07UniformG11Identifiers6UTTypeVGAA0cN0VSgAA05InputpQ0OYttcfC")
    public convenience init(encoreDescription description: LocalizedStringResource?,
                            defaultValue: Value.UnwrappedType?, supportedContentTypes: [UTType],
                            requestValueDialog: IntentDialog?, inputConnectionBehavior: InputConnectionBehavior) {
        self.init(ios16Title: "", description: description, default: defaultValue,
                  supportedTypeIdentifiers: supportedContentTypes.map(\.identifier),
                  requestValueDialog: requestValueDialog, inputConnectionBehavior: inputConnectionBehavior)
    }
}

// MARK: - Dependencies

// shims/intents' IntentParameterDependency always reports no context, so no
// projection exists; the accessor reads the intent it would project.
public final class IntentProjection<Intent: AppIntent> {
    private let intent: Intent
    private init(_ intent: Intent) { self.intent = intent }

    public subscript<Value: _IntentValue>(dynamicMember keyPath: KeyPath<Intent, Value>) -> Value.UnwrappedType {
        intent[keyPath: keyPath] as! Value.UnwrappedType
    }
}

// MARK: - Opening URLs

public struct OpenURLIntent: AppIntent {
    public static var title: LocalizedStringResource = "Open URL"
    // Only a foreground app may open a URL.
    public static var openAppWhenRun: Bool { true }
    private var url: URL?
    public init() {}
    public init(_ url: URL) { self.url = url }

    public func perform() async throws -> some IntentResult {
        guard await encoreOpen() else { throw CocoaError(.featureUnsupported) }
        return .result()
    }

    @MainActor @discardableResult
    fileprivate func encoreOpen() -> Bool {
        // Absent in extensions, which cannot open URLs this way.
        let shared = NSSelectorFromString("sharedApplication")
        guard let url, let type = NSClassFromString("UIApplication") as? NSObject.Type,
              type.responds(to: shared),
              let application = type.perform(shared)?.takeUnretainedValue() as? NSObject else { return false }
        application.perform(NSSelectorFromString("openURL:"), with: url as NSURL)
        return true
    }
}

extension IntentResult {
    // iOS 18's type-erased result has nowhere to keep the follow-up intent.
    // A URL is opened right away; other intents are not run.
    @_silgen_name("$s10AppIntents12IntentResultPAAE6result05opensC0AA0cD9ContainerVys5NeverOA3IGqd___tAJRszAA0aC0Rd__lFZ")
    public static func encoreResult<Opened: AppIntent>(opensIntent: Opened) -> Self
        where Self == IntentResultContainer<Never, Never, Never, Never> {
        if let link = opensIntent as? OpenURLIntent {
            Task { @MainActor in link.encoreOpen() }
        }
        return .result()
    }
}

// MARK: - Protocol additions

public protocol AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] { get }
}
extension AppIntentsPackage {
    public static var includedPackages: [any AppIntentsPackage.Type] { [] }
}

// The SDK's protocols share their names and base conformances with the ones
// shims/intents builds for iOS 16.
@available(iOS 18.0, macCatalyst 18.0, *)
extension IndexedEntity {
    public var attributeSet: CSSearchableItemAttributeSet {
        let attributes = CSSearchableItemAttributeSet(contentType: .item)
        let display = displayRepresentation
        attributes.title = String(localized: display.title)
        if let subtitle = display.subtitle { attributes.contentDescription = String(localized: subtitle) }
        return attributes
    }
}

@available(iOS 18.0, macCatalyst 18.0, *)
extension AssistantSchemaIntent {
    public static var title: LocalizedStringResource { "\(String(describing: Self.self))" }
}

// MARK: - Resolver result builder

// Apple's ResolverSpecificationBuilder.Specification is a variadic generic type,
// which iOS 16's Swift runtime cannot instantiate. This non-generic type stands
// in for it; AppIntentsResolvers.s gives it Apple's symbol names and adapts the
// parameter-pack calling convention.
public struct EncoreResolverSpecification: ResolverSpecification {
    public typealias Output = String
    let resolvers: [any Resolver]

    public func makeIterator() -> IndexingIterator<[any Resolver]> { resolvers.makeIterator() }

    private var types: [ObjectIdentifier] { resolvers.map { ObjectIdentifier(Swift.type(of: $0) as Any.Type) } }
    public static func == (a: EncoreResolverSpecification, b: EncoreResolverSpecification) -> Bool {
        a.types == b.types
    }
    public func hash(into hasher: inout Hasher) { hasher.combine(types) }
}

extension ResolverSpecificationBuilder {
    @_silgen_name("$s10AppIntents28ResolverSpecificationBuilderO15buildExpressionyqd__qd__6OutputQyd__RszAA0C0Rd__lFZ")
    public static func encoreExpression<R: Resolver>(_ expression: R) -> R where R.Output == Property {
        expression
    }

    @_silgen_name("$s10AppIntents28ResolverSpecificationBuilderO17buildPartialBlock5firstAC0D0Vyx_xqd___QPGqd___tAA0C0Rd__lFZ")
    public static func encoreBlock<R: Resolver>(first: R) -> EncoreResolverSpecification {
        EncoreResolverSpecification(resolvers: [first])
    }
}

// Reached from the assembly adapter for buildPartialBlock(accumulated:next:).
@_silgen_name("encoreResolverAppend")
public func encoreResolverAppend<R: Resolver>(_ accumulated: UnsafePointer<EncoreResolverSpecification>,
                                              _ next: UnsafePointer<R>) -> EncoreResolverSpecification {
    EncoreResolverSpecification(resolvers: accumulated.pointee.resolvers + [next.pointee])
}
