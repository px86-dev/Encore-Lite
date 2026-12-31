// State, environment, text, font, color and progress gaps from SwiftUI 14/15 on iOS 13.1.
// Swift 5, module EncoreUI13 with module-abi-name SwiftUI (-enable-library-evolution).
import CoreGraphics
import Foundation
import SwiftUI
import UIKit

// MARK: - Small value types

public enum DynamicTypeSize: Hashable, Comparable, CaseIterable, Sendable {
    case xSmall
    case small
    case medium
    case large
    case xLarge
    case xxLarge
    case xxxLarge
    case accessibility1
    case accessibility2
    case accessibility3
    case accessibility4
    case accessibility5

    public var isAccessibilitySize: Bool {
        switch self {
        case .accessibility1, .accessibility2, .accessibility3, .accessibility4, .accessibility5:
            return true
        default:
            return false
        }
    }

    private var order: Int {
        switch self {
        case .xSmall: return 0
        case .small: return 1
        case .medium: return 2
        case .large: return 3
        case .xLarge: return 4
        case .xxLarge: return 5
        case .xxxLarge: return 6
        case .accessibility1: return 7
        case .accessibility2: return 8
        case .accessibility3: return 9
        case .accessibility4: return 10
        case .accessibility5: return 11
        }
    }

    public static func < (a: DynamicTypeSize, b: DynamicTypeSize) -> Bool {
        a.order < b.order
    }
}

public struct SubmitLabel: Sendable {
    private enum Kind: Sendable {
        case done, go, send, join, route, search, `return`, next, `continue`
    }

    private let kind: Kind

    private init(_ kind: Kind) {
        self.kind = kind
    }

    public static var done: SubmitLabel { SubmitLabel(.done) }
    public static var go: SubmitLabel { SubmitLabel(.go) }
    public static var send: SubmitLabel { SubmitLabel(.send) }
    public static var join: SubmitLabel { SubmitLabel(.join) }
    public static var route: SubmitLabel { SubmitLabel(.route) }
    public static var search: SubmitLabel { SubmitLabel(.search) }
    public static var `return`: SubmitLabel { SubmitLabel(.return) }
    public static var next: SubmitLabel { SubmitLabel(.next) }
    public static var `continue`: SubmitLabel { SubmitLabel(.continue) }
}

public struct TextInputAutocapitalization: Sendable {
    fileprivate enum Kind: Sendable {
        case never, words, sentences, characters
    }

    fileprivate let kind: Kind

    fileprivate init(_ kind: Kind) {
        self.kind = kind
    }

    public static var never: TextInputAutocapitalization { TextInputAutocapitalization(.never) }
    public static var words: TextInputAutocapitalization { TextInputAutocapitalization(.words) }
    public static var sentences: TextInputAutocapitalization { TextInputAutocapitalization(.sentences) }
    public static var characters: TextInputAutocapitalization { TextInputAutocapitalization(.characters) }
}

public struct AccessibilityTechnologies: SetAlgebra, Sendable {
    private var rawValue: UInt8

    public typealias Element = AccessibilityTechnologies
    public typealias ArrayLiteralElement = AccessibilityTechnologies

    public static let voiceOver = AccessibilityTechnologies(rawValue: 1 << 0)
    public static let switchControl = AccessibilityTechnologies(rawValue: 1 << 1)

    public init() {
        self.rawValue = 0
    }

    private init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public func contains(_ member: AccessibilityTechnologies) -> Bool {
        (rawValue & member.rawValue) != 0
    }

    public func union(_ other: AccessibilityTechnologies) -> AccessibilityTechnologies {
        AccessibilityTechnologies(rawValue: rawValue | other.rawValue)
    }

    public mutating func formUnion(_ other: AccessibilityTechnologies) {
        rawValue |= other.rawValue
    }

    public func intersection(_ other: AccessibilityTechnologies) -> AccessibilityTechnologies {
        AccessibilityTechnologies(rawValue: rawValue & other.rawValue)
    }

    public mutating func formIntersection(_ other: AccessibilityTechnologies) {
        rawValue &= other.rawValue
    }

    public func symmetricDifference(_ other: AccessibilityTechnologies) -> AccessibilityTechnologies {
        AccessibilityTechnologies(rawValue: rawValue ^ other.rawValue)
    }

    public mutating func formSymmetricDifference(_ other: AccessibilityTechnologies) {
        rawValue ^= other.rawValue
    }

    public mutating func insert(_ newMember: AccessibilityTechnologies) -> (inserted: Bool, memberAfterInsert: AccessibilityTechnologies) {
        let inserted = !contains(newMember)
        rawValue |= newMember.rawValue
        return (inserted, newMember)
    }

    public mutating func remove(_ member: AccessibilityTechnologies) -> AccessibilityTechnologies? {
        guard contains(member) else { return nil }
        rawValue &= ~member.rawValue
        return member
    }

    public mutating func update(with newMember: AccessibilityTechnologies) -> AccessibilityTechnologies? {
        let old = contains(newMember) ? newMember : nil
        rawValue |= newMember.rawValue
        return old
    }

    public static func == (a: AccessibilityTechnologies, b: AccessibilityTechnologies) -> Bool {
        a.rawValue == b.rawValue
    }
}

// MARK: - Dynamic type and environment

private func encoreDynamicTypeSize(from category: UIContentSizeCategory) -> DynamicTypeSize {
    switch category {
    case .extraSmall: return .xSmall
    case .small: return .small
    case .medium: return .medium
    case .large: return .large
    case .extraLarge: return .xLarge
    case .extraExtraLarge: return .xxLarge
    case .extraExtraExtraLarge: return .xxxLarge
    case .accessibilityMedium: return .accessibility1
    case .accessibilityLarge: return .accessibility2
    case .accessibilityExtraLarge: return .accessibility3
    case .accessibilityExtraExtraLarge: return .accessibility4
    case .accessibilityExtraExtraExtraLarge: return .accessibility5
    default: return .large
    }
}

private func encoreCurrentDynamicTypeSize() -> DynamicTypeSize {
    encoreDynamicTypeSize(from: UIApplication.shared.preferredContentSizeCategory)
}

extension UIContentSizeCategory {
    public init(_ dynamicTypeSize: DynamicTypeSize?) {
        guard let size = dynamicTypeSize else {
            self = .large
            return
        }
        switch size {
        case .xSmall: self = .extraSmall
        case .small: self = .small
        case .medium: self = .medium
        case .large: self = .large
        case .xLarge: self = .extraLarge
        case .xxLarge: self = .extraExtraLarge
        case .xxxLarge: self = .extraExtraExtraLarge
        case .accessibility1: self = .accessibilityMedium
        case .accessibility2: self = .accessibilityLarge
        case .accessibility3: self = .accessibilityExtraLarge
        case .accessibility4: self = .accessibilityExtraExtraLarge
        case .accessibility5: self = .accessibilityExtraExtraExtraLarge
        }
    }
}

private struct EncoreListRowSpacingKey: EnvironmentKey {
    static var defaultValue: CGFloat? { nil }
}

private struct EncoreDynamicTypeSizeKey: EnvironmentKey {
    static var defaultValue: DynamicTypeSize { encoreCurrentDynamicTypeSize() }
}

private struct EncoreTextCaseKey: EnvironmentKey {
    static var defaultValue: EncoreTextCase? { nil }
}

private struct EncoreTintColorKey: EnvironmentKey {
    static var defaultValue: Color? { nil }
}

extension EnvironmentValues {
    public var listRowSpacing: CGFloat? {
        get { self[EncoreListRowSpacingKey.self] }
        set { self[EncoreListRowSpacingKey.self] = newValue }
    }

    public var dynamicTypeSize: DynamicTypeSize {
        get { self[EncoreDynamicTypeSizeKey.self] }
        set { self[EncoreDynamicTypeSizeKey.self] = newValue }
    }

    public var textCase: EncoreTextCase? {
        get { self[EncoreTextCaseKey.self] }
        set { self[EncoreTextCaseKey.self] = newValue }
    }

    public var tintColor: Color? {
        get { self[EncoreTintColorKey.self] }
        set { self[EncoreTintColorKey.self] = newValue }
    }
}

// MARK: - ScaledMetric

private func EncoreUIFontTextStyle(_ style: Font.TextStyle) -> UIFont.TextStyle {
    switch style {
    case .largeTitle: return .largeTitle
    case .title: return .title1
    case .headline: return .headline
    case .subheadline: return .subheadline
    case .body: return .body
    case .callout: return .callout
    case .footnote: return .footnote
    case .caption: return .caption1
    @unknown default: return .body
    }
}

@propertyWrapper
public struct ScaledMetric<Value>: DynamicProperty where Value: BinaryFloatingPoint {
    private let base: Value
    private let textStyle: UIFont.TextStyle

    public init(wrappedValue: Value, relativeTo textStyle: Font.TextStyle) {
        self.base = wrappedValue
        self.textStyle = EncoreUIFontTextStyle(textStyle)
    }

    public init(wrappedValue: Value) {
        self.base = wrappedValue
        self.textStyle = .body
    }

    public var wrappedValue: Value {
        let metrics = UIFontMetrics(forTextStyle: textStyle)
        let scaled = metrics.scaledValue(for: CGFloat(Double(base)))
        return Value(Double(scaled))
    }
}

// MARK: - AccessibilityFocusState

@propertyWrapper
public struct AccessibilityFocusState<Value: Hashable>: DynamicProperty {
    @State private var value: Value
    private let technologies: AccessibilityTechnologies?

    public init() where Value == Bool {
        _value = State(wrappedValue: false)
        technologies = nil
    }

    public init(for technologies: AccessibilityTechnologies) where Value == Bool {
        _value = State(wrappedValue: false)
        self.technologies = technologies
    }

    public init<T>() where Value == T?, T: Hashable {
        _value = State(wrappedValue: Optional<T>.none)
        technologies = nil
    }

    public init<T>(for technologies: AccessibilityTechnologies) where Value == T?, T: Hashable {
        _value = State(wrappedValue: Optional<T>.none)
        self.technologies = technologies
    }

    public var wrappedValue: Value {
        get { value }
        nonmutating set { value = newValue }
    }

    public var projectedValue: AccessibilityFocusState<Value>.Binding {
        AccessibilityFocusState<Value>.Binding(_binding: _value.projectedValue)
    }

    @propertyWrapper
    public struct Binding {
        private var _binding: SwiftUI.Binding<Value>

        fileprivate init(_binding: SwiftUI.Binding<Value>) {
            self._binding = _binding
        }

        public var wrappedValue: Value {
            get { _binding.wrappedValue }
            nonmutating set { _binding.wrappedValue = newValue }
        }

        public var projectedValue: AccessibilityFocusState<Value>.Binding {
            self
        }
    }
}

// MARK: - StateObject storage shape

extension StateObject {
    public enum Storage {
        case initially(() -> ObjectType)
        case object(ObservedObject<ObjectType>)
    }
}

// MARK: - AppStorage Bool

private struct EncoreBoolStorage: RawRepresentable {
    typealias RawValue = Int

    var value: Bool

    init(_ value: Bool) {
        self.value = value
    }

    init?(rawValue: Int) {
        self.value = rawValue != 0
    }

    var rawValue: Int {
        value ? 1 : 0
    }
}

extension AppStorage {
    public init(wrappedValue: Value, _ key: String, store: UserDefaults? = nil) where Value == Bool {
        let storage = AppStorage<EncoreBoolStorage>(
            wrappedValue: EncoreBoolStorage(wrappedValue),
            key,
            store: store
        )
        self = unsafeBitCast(storage, to: AppStorage<Value>.self)
    }
}

// MARK: - Text extensions

public enum EncoreTextCase: Hashable, Sendable {
    case uppercase
    case lowercase
}

public struct EncoreTextLineStyle: Hashable, Sendable {
    public init() {}

    public static let single = EncoreTextLineStyle()
}

extension Text {
    public func accessibilityLabel(_ labelKey: LocalizedStringKey) -> Text {
        self
    }

    public init(_ image: Image) {
        self.init(verbatim: "")
    }
}

@available(iOS 15.0, *)
extension Text {
    public init<F: FormatStyle>(_ input: F.FormatInput, format: F) where F.FormatInput: Equatable, F.FormatOutput == String {
        self.init(verbatim: format.format(input))
    }

    public init(_ attributedContent: AttributedString) {
        self.init(verbatim: String(attributedContent.characters))
    }
}

// MARK: - Font extensions

extension Font {
    public static let caption2: Font = .system(size: 11, weight: .regular, design: .default)

    public static func custom(_ name: String, size: CGFloat, relativeTo textStyle: Font.TextStyle) -> Font {
        let metrics = UIFontMetrics(forTextStyle: EncoreUIFontTextStyle(textStyle))
        let scaled = metrics.scaledValue(for: size)
        return Font.custom(name, size: scaled)
    }

    public static func custom(_ name: String, fixedSize: CGFloat) -> Font {
        Font.custom(name, size: fixedSize)
    }
}

// MARK: - Color extensions

extension Color {
    public init(_ cgColor: CGColor) {
        self.init(UIColor(cgColor: cgColor))
    }
}

@available(iOS 15.0, *)
extension Color {
    public func _apply(to shape: inout _ShapeStyle_Shape) {}
}

private func EncoreColorFromMirror(_ value: Any, depth: Int) -> UIColor? {
    if let color = value as? UIColor { return color }
    guard depth < 5 else { return nil }
    let mirror = Mirror(reflecting: value)
    for child in mirror.children {
        if let found = EncoreColorFromMirror(child.value, depth: depth + 1) { return found }
    }
    if let superMirror = mirror.superclassMirror {
        for child in superMirror.children {
            if let found = EncoreColorFromMirror(child.value, depth: depth + 1) { return found }
        }
    }
    return nil
}

extension UIColor {
    public convenience init(_ color: Color) {
        if let converted = EncoreColorFromMirror(color, depth: 0) {
            self.init(cgColor: converted.cgColor)
        } else {
            self.init(white: 0, alpha: 0)
        }
    }
}

// MARK: - ShapeStyle additions

@available(iOS 15.0, *)
extension ShapeStyle {
    public func _apply(to shape: inout _ShapeStyle_Shape) {}

    public static func _apply(to type: inout _ShapeStyle_ShapeType) {}
}

extension ShapeStyle {
    public static func _makeView<S>(view: _GraphValue<_ShapeView<S, Self>>, inputs: _ViewInputs) -> _ViewOutputs where S: Shape {
        _ShapeView<S, Self>._makeView(view: view, inputs: inputs)
    }
}

@available(iOS 15.0, *)
private final class EncoreAnyShapeStyleBox: @unchecked Sendable {
    let applyBody: (inout _ShapeStyle_Shape) -> Void

    init<S: ShapeStyle>(_ style: S) {
        self.applyBody = { shape in
            style._apply(to: &shape)
        }
    }
}

@available(iOS 15.0, *)
public struct AnyShapeStyle: ShapeStyle {
    private let box: EncoreAnyShapeStyleBox

    public init<S: ShapeStyle>(_ style: S) {
        self.box = EncoreAnyShapeStyleBox(style)
    }

    public func _apply(to shape: inout _ShapeStyle_Shape) {
        box.applyBody(&shape)
    }

    public static func _apply(to type: inout _ShapeStyle_ShapeType) {}
}

@available(iOS 15.0, *)
public struct TintShapeStyle: ShapeStyle {
    public init() {}

    public func _apply(to shape: inout _ShapeStyle_Shape) {}

    public static func _apply(to type: inout _ShapeStyle_ShapeType) {}
}

// MARK: - Binding conformances

extension Binding: Identifiable where Value: Identifiable {
    public var id: Value.ID { wrappedValue.id }
}

extension Binding: RandomAccessCollection where Value: MutableCollection, Value: RandomAccessCollection {
    public typealias Index = Value.Index
    public typealias Element = Binding<Value.Element>
    public typealias Iterator = IndexingIterator<Binding<Value>>
    public typealias SubSequence = Slice<Binding<Value>>

    public var startIndex: Index { wrappedValue.startIndex }
    public var endIndex: Index { wrappedValue.endIndex }
    public var indices: Value.Indices { wrappedValue.indices }

    public func index(after i: Index) -> Index {
        wrappedValue.index(after: i)
    }

    public func formIndex(after i: inout Index) {
        wrappedValue.formIndex(after: &i)
    }

    public func index(before i: Index) -> Index {
        wrappedValue.index(before: i)
    }

    public func formIndex(before i: inout Index) {
        wrappedValue.formIndex(before: &i)
    }

    public subscript(position: Index) -> Binding<Value.Element> {
        let binding = self
        return Binding<Value.Element>(
            get: { binding.wrappedValue[position] },
            set: { newValue in
                var collection = binding.wrappedValue
                collection[position] = newValue
                binding.wrappedValue = collection
            }
        )
    }
}

// MARK: - Buttons and text fields

extension Button where Label == Text {
    public init(_ titleKey: LocalizedStringKey, role: ButtonRole?, action: @escaping () -> Void) {
        self.init(titleKey, action: action)
    }

    @_disfavoredOverload
    public init<S>(_ title: S, role: ButtonRole?, action: @escaping () -> Void) where S: StringProtocol {
        self.init(title, action: action)
    }
}

extension TextField where Label == Text {
    public init(_ titleKey: LocalizedStringKey, text: Binding<String>, prompt: Text?) {
        self.init(titleKey, text: text, onEditingChanged: { _ in }, onCommit: {})
    }

    @_disfavoredOverload
    public init<S>(_ title: S, text: Binding<String>, prompt: Text?) where S: StringProtocol {
        self.init(title, text: text, onEditingChanged: { _ in }, onCommit: {})
    }
}

@available(iOS 15.0, *)
extension TextField where Label == Text {
    @_disfavoredOverload
    public init<S, F>(_ title: S,
                      value: Binding<F.FormatInput?>,
                      format: F,
                      prompt: Text? = nil) where S: StringProtocol, F: ParseableFormatStyle, F.FormatOutput == String {
        let text = Binding<String>(
            get: { value.wrappedValue.map { format.format($0) } ?? "" },
            set: { _ in }
        )
        self.init(title, text: text, onEditingChanged: { _ in }, onCommit: {})
    }
}

// MARK: - SwitchToggleStyle

extension SwitchToggleStyle {
    public init(tint: Color) {
        self.init()
    }
}

// MARK: - VerticalEdge.Set

extension VerticalEdge {
    public struct Set: OptionSet, Sendable {
        public let rawValue: Int8

        public init(rawValue: Int8) {
            self.rawValue = rawValue
        }

        public static let top = VerticalEdge.Set(rawValue: 1 << 0)
        public static let bottom = VerticalEdge.Set(rawValue: 1 << 1)
        public static let all = VerticalEdge.Set(rawValue: 3)
    }
}

// MARK: - GeometryEffect

@available(iOS 14.0, *)
extension GeometryEffect {
    public static func _viewListCount(inputs: _ViewListCountInputs,
                                      body: (_ViewListCountInputs) -> Int?) -> Int? {
        _ = body
        return nil
    }
}

// MARK: - ProgressView

extension ProgressView {
    public init<V>(value: V?, total: V = 1.0) where Label == EmptyView, CurrentValueLabel == EmptyView, V: BinaryFloatingPoint {
        self.init()
    }
}

public protocol ProgressViewStyle {
    associatedtype Body: View

    @ViewBuilder func makeBody(configuration: Self.Configuration) -> Self.Body

    typealias Configuration = ProgressViewStyleConfiguration
}

public struct ProgressViewStyleConfiguration {
    public struct Label: View {
        fileprivate let content: AnyView

        fileprivate init(_ content: AnyView) {
            self.content = content
        }

        public var body: AnyView { content }
    }

    public struct CurrentValueLabel: View {
        fileprivate let content: AnyView

        fileprivate init(_ content: AnyView) {
            self.content = content
        }

        public var body: AnyView { content }
    }

    public let fractionCompleted: Double?
    public var label: Label?
    public var currentValueLabel: CurrentValueLabel?

    fileprivate init(fractionCompleted: Double? = nil,
                     label: Label? = nil,
                     currentValueLabel: CurrentValueLabel? = nil) {
        self.fractionCompleted = fractionCompleted
        self.label = label
        self.currentValueLabel = currentValueLabel
    }
}

public struct CircularProgressViewStyle: ProgressViewStyle {
    private let tint: Color?

    public init() {
        self.tint = nil
    }

    public init(tint: Color) {
        self.tint = tint
    }

    @ViewBuilder
    public func makeBody(configuration: Configuration) -> some View {
        EncoreCircularProgressBody(tint: tint)
    }
}

private struct EncoreCircularProgressBody: View {
    let tint: Color?

    var body: some View {
        EncoreCircularProgressView(tint: tint)
    }
}

private struct EncoreCircularProgressView: UIViewRepresentable {
    let tint: Color?

    func makeUIView(context: Context) -> UIActivityIndicatorView {
        let indicator = UIActivityIndicatorView(style: .medium)
        if let tint = tint {
            indicator.color = UIColor(tint)
        }
        indicator.startAnimating()
        return indicator
    }

    func updateUIView(_ uiView: UIActivityIndicatorView, context: Context) {
        if let tint = tint {
            uiView.color = UIColor(tint)
        }
        if !uiView.isAnimating {
            uiView.startAnimating()
        }
    }
}

// MARK: - AttributeScopes.SwiftUIAttributes

@available(iOS 15.0, *)
public struct SwiftUIAttributes: AttributeScope {
    public init() {}
    public typealias DecodingConfiguration = AttributeScopeCodableConfiguration
    public typealias EncodingConfiguration = AttributeScopeCodableConfiguration

    @frozen
    public enum FontAttribute: AttributedStringKey {
        public typealias Value = Font
        public static let name = "SwiftUI.Font"
    }

    @frozen
    public enum ForegroundColorAttribute: AttributedStringKey {
        public typealias Value = Color
        public static let name = "SwiftUI.ForegroundColor"
    }

    @frozen
    public enum StrikethroughStyleAttribute: AttributedStringKey {
        public typealias Value = EncoreTextLineStyle
        public static let name = "SwiftUI.StrikethroughStyle"
    }

    @frozen
    public enum UnderlineStyleAttribute: AttributedStringKey {
        public typealias Value = EncoreTextLineStyle
        public static let name = "SwiftUI.UnderlineStyle"
    }
}
