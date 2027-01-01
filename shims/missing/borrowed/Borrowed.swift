// Conformances that types of iOS 16 gained later. The SDK declares them already, so the compiler ignores a second declaration
// here and emits nothing. Each is written for a stand-in instead, a struct holding just the real value and therefore laid out like
// it, and build_missing.py re-points the record the compiler makes at the real type (see BORROWED there).
import Foundation
import SwiftUI
import Observation
#if ENCORE_IOS15
import CoreMedia
import _StringProcessing
#endif

public struct EncoreUUID: Comparable {
    let value: UUID
    public static func == (a: Self, b: Self) -> Bool { a.value == b.value }
    public static func < (a: Self, b: Self) -> Bool {
        withUnsafeBytes(of: a.value) { a in withUnsafeBytes(of: b.value) { b in a.lexicographicallyPrecedes(b) } }
    }
}

// Which stream it is of: the object they share is all there is in it.
public struct EncoreStreamContinuation<Element>: Hashable {
    let value: AsyncStream<Element>.Continuation
    private var stream: UInt { unsafeBitCast(value, to: UInt.self) }
    public static func == (a: Self, b: Self) -> Bool { a.stream == b.stream }
    public func hash(into hasher: inout Hasher) { hasher.combine(stream) }
}

public struct EncoreAnimation: Hashable {
    let value: Animation
    public static func == (a: Self, b: Self) -> Bool { a.value == b.value }
    // Two equal ones print alike; which numbers it has cannot be read otherwise.
    public func hash(into hasher: inout Hasher) { hasher.combine(String(describing: value)) }
}

public struct EncoreKeyEquivalent: Hashable {
    let value: KeyEquivalent
    public static func == (a: Self, b: Self) -> Bool { a.value.character == b.value.character }
    public func hash(into hasher: inout Hasher) { hasher.combine(value.character) }
}

#if !ENCORE_IOS15
public struct EncoreKeyboardMode: Hashable {
    let value: ScrollDismissesKeyboardMode
    private var name: String { String(describing: value) }
    public static func == (a: Self, b: Self) -> Bool { a.name == b.name }
    public func hash(into hasher: inout Hasher) { hasher.combine(name) }
}
#endif

public struct EncoreButtonShape: InsettableShape {
    let value: ButtonBorderShape
    nonisolated public func path(in rect: CGRect) -> Path { EncoreButtonOutline.path(value, rect) }
    nonisolated public func inset(by amount: CGFloat) -> EncoreButtonInset { EncoreButtonInset(value: value, amount: amount) }
}
public struct EncoreButtonInset: InsettableShape {
    let value: ButtonBorderShape
    var amount: CGFloat
    nonisolated public var animatableData: CGFloat { get { amount } set { amount = newValue } }
    nonisolated public func path(in rect: CGRect) -> Path { EncoreButtonOutline.path(value, rect.insetBy(dx: amount, dy: amount)) }
    nonisolated public func inset(by more: CGFloat) -> EncoreButtonInset { EncoreButtonInset(value: value, amount: amount + more) }
}
enum EncoreButtonOutline {
    nonisolated static func path(_ shape: ButtonBorderShape, _ rect: CGRect) -> Path {
        guard !rect.isNull else { return Path() }
        // Which one it is shows in its description only; anything else is drawn as buttons are by default.
        let kind = String(describing: shape)
        if kind.range(of: "capsule") != nil || kind.range(of: "circle") != nil { return Capsule().path(in: rect) }
        return RoundedRectangle(cornerRadius: min(8, rect.height / 2), style: .continuous).path(in: rect)
    }
}

public final class EncoreRenderer<Content: View>: Observable {}

public struct EncoreCalendarIdentifier: CustomDebugStringConvertible {
    let value: Calendar.Identifier
    // Never String(describing:): it finds this very conformance.
    public var debugDescription: String {
        switch value {
        case .gregorian: "gregorian"
        case .buddhist: "buddhist"
        case .chinese: "chinese"
        case .coptic: "coptic"
        case .ethiopicAmeteMihret: "ethiopic"
        case .ethiopicAmeteAlem: "ethiopic-amete-alem"
        case .hebrew: "hebrew"
        case .iso8601: "iso8601"
        case .indian: "indian"
        case .islamic: "islamic"
        case .islamicCivil: "islamic-civil"
        case .japanese: "japanese"
        case .persian: "persian"
        case .republicOfChina: "roc"
        case .islamicTabular: "islamic-tbla"
        case .islamicUmmAlQura: "islamic-umalqura"
        @unknown default: "unknown"
        }
    }
}
public struct EncoreCollation: CustomDebugStringConvertible { let value: Locale.Collation; public var debugDescription: String { value.identifier } }
public struct EncoreCurrency: CustomDebugStringConvertible { let value: Locale.Currency; public var debugDescription: String { value.identifier } }
public struct EncoreLanguage: CustomDebugStringConvertible { let value: Locale.LanguageCode; public var debugDescription: String { value.identifier } }
public struct EncoreMeasurement: CustomDebugStringConvertible { let value: Locale.MeasurementSystem; public var debugDescription: String { value.identifier } }
public struct EncoreNumbering: CustomDebugStringConvertible { let value: Locale.NumberingSystem; public var debugDescription: String { value.identifier } }
public struct EncoreRegion: CustomDebugStringConvertible { let value: Locale.Region; public var debugDescription: String { value.identifier } }
public struct EncoreScript: CustomDebugStringConvertible { let value: Locale.Script; public var debugDescription: String { value.identifier } }
public struct EncoreSubdivision: CustomDebugStringConvertible { let value: Locale.Subdivision; public var debugDescription: String { value.identifier } }
public struct EncoreVariant: CustomDebugStringConvertible { let value: Locale.Variant; public var debugDescription: String { value.identifier } }
public struct EncoreStringIndex: CustomDebugStringConvertible {
    let value: String.Index
    // As in 23[utf8]+1: how far into the text, counted in which units, and how far into a character of the other encoding.
    public var debugDescription: String {
        let bits = unsafeBitCast(value, to: UInt64.self), inside = bits >> 14 & 3
        let unit = switch bits >> 2 & 3 { case 1: "utf8"; case 2: "utf16"; case 3: "any"; default: "unknown" }
        return "\(bits >> 16)[\(unit)]" + (inside == 0 ? "" : "+\(inside)")
    }
}

public struct EncoreUnitCurve: Hashable {
    let value: UnitCurve
    private var name: String { String(reflecting: value) }
    public static func == (a: Self, b: Self) -> Bool { a.name == b.name }
    public func hash(into hasher: inout Hasher) { hasher.combine(name) }
}
public struct EncoreBound<Value> { var value: Value }
extension EncoreBound: Identifiable where Value: Identifiable { public var id: Value.ID { value.id } }

// The same for apps that call these directly, under Apple's names.
extension UUID {
    @_silgen_name("$s10Foundation4UUIDV1loiySbAC_ACtFZ") public static func encoreLess(_ a: UUID, _ b: UUID) -> Bool { EncoreUUID(value: a) < EncoreUUID(value: b) }
}
extension Animation {
    @_silgen_name("$s7SwiftUI9AnimationV4hash4intoys6HasherVz_tF") public func encoreHash(into hasher: inout Hasher) { EncoreAnimation(value: self).hash(into: &hasher) }
    @_silgen_name("$s7SwiftUI9AnimationV9hashValueSivg") public func encoreHashValue() -> Int { EncoreAnimation(value: self).hashValue }
}
#if !ENCORE_IOS15
extension ScrollDismissesKeyboardMode {
    @_silgen_name("$s7SwiftUI27ScrollDismissesKeyboardModeV2eeoiySbAC_ACtFZ") public static func encoreEqual(_ a: Self, _ b: Self) -> Bool { EncoreKeyboardMode(value: a) == EncoreKeyboardMode(value: b) }
    @_silgen_name("$s7SwiftUI27ScrollDismissesKeyboardModeV4hash4intoys6HasherVz_tF") public func encoreHash(into hasher: inout Hasher) { EncoreKeyboardMode(value: self).hash(into: &hasher) }
    @_silgen_name("$s7SwiftUI27ScrollDismissesKeyboardModeV9hashValueSivg") public func encoreHashValue() -> Int { EncoreKeyboardMode(value: self).hashValue }
}
#endif
extension UnitCurve {
    @_silgen_name("$s7SwiftUI9UnitCurveV4hash4intoys6HasherVz_tF") public func encoreHash(into hasher: inout Hasher) { EncoreUnitCurve(value: self).hash(into: &hasher) }
    @_silgen_name("$s7SwiftUI9UnitCurveV9hashValueSivg") public func encoreHashValue() -> Int { EncoreUnitCurve(value: self).hashValue }
    // Quarter circles, as near as a cubic curve comes to them.
    @_silgen_name("$s7SwiftUI9UnitCurveV14circularEaseInACvgZ") public static func encoreCircularIn() -> UnitCurve { .bezier(startControlPoint: UnitPoint(x: 0.55, y: 0), endControlPoint: UnitPoint(x: 1, y: 0.45)) }
    @_silgen_name("$s7SwiftUI9UnitCurveV15circularEaseOutACvgZ") public static func encoreCircularOut() -> UnitCurve { .bezier(startControlPoint: UnitPoint(x: 0, y: 0.55), endControlPoint: UnitPoint(x: 0.45, y: 1)) }
    @_silgen_name("$s7SwiftUI9UnitCurveV17circularEaseInOutACvgZ") public static func encoreCircularInOut() -> UnitCurve { .bezier(startControlPoint: UnitPoint(x: 0.85, y: 0), endControlPoint: UnitPoint(x: 0.15, y: 1)) }
    @_silgen_name("$s7SwiftUI9UnitCurveV13easeInEaseOutACvgZ") public static func encoreInOut() -> UnitCurve { .easeInOut }
}
extension Bindable where Value: Identifiable {
    @_silgen_name("$s7SwiftUI8BindableVAAs12IdentifiableRzlE2id2IDQzvg") public func encoreID() -> Value.ID { wrappedValue.id }
}
extension ButtonBorderShape {
    // The result's type is Apple's own, which apps have compiled in.
    @_silgen_name("$s7SwiftUI17ButtonBorderShapeV5inset2byQr12CoreGraphics7CGFloatV_tF") public func encoreInset(by amount: CGFloat) -> some InsettableShape { EncoreButtonInset(value: self, amount: amount) }
}
extension Calendar.Identifier { @_silgen_name("$s10Foundation8CalendarV10IdentifierO16debugDescriptionSSvg") public func encoreDebug() -> String { EncoreCalendarIdentifier(value: self).debugDescription } }
extension Locale.Collation { @_silgen_name("$s10Foundation6LocaleV9CollationV16debugDescriptionSSvg") public func encoreDebug() -> String { identifier } }
extension Locale.Currency { @_silgen_name("$s10Foundation6LocaleV8CurrencyV16debugDescriptionSSvg") public func encoreDebug() -> String { identifier } }
extension Locale.LanguageCode { @_silgen_name("$s10Foundation6LocaleV12LanguageCodeV16debugDescriptionSSvg") public func encoreDebug() -> String { identifier } }
extension Locale.MeasurementSystem { @_silgen_name("$s10Foundation6LocaleV17MeasurementSystemV16debugDescriptionSSvg") public func encoreDebug() -> String { identifier } }
extension Locale.NumberingSystem { @_silgen_name("$s10Foundation6LocaleV15NumberingSystemV16debugDescriptionSSvg") public func encoreDebug() -> String { identifier } }
extension Locale.Region { @_silgen_name("$s10Foundation6LocaleV6RegionV16debugDescriptionSSvg") public func encoreDebug() -> String { identifier } }
extension Locale.Script { @_silgen_name("$s10Foundation6LocaleV6ScriptV16debugDescriptionSSvg") public func encoreDebug() -> String { identifier } }
extension Locale.Subdivision { @_silgen_name("$s10Foundation6LocaleV11SubdivisionV16debugDescriptionSSvg") public func encoreDebug() -> String { identifier } }
extension Locale.Variant { @_silgen_name("$s10Foundation6LocaleV7VariantV16debugDescriptionSSvg") public func encoreDebug() -> String { identifier } }

#if ENCORE_IOS15
// Image can be shared since iOS 16.
import CoreTransferable
public struct EncorePicture: Transferable {
    let value: Image
    public static var transferRepresentation: some TransferRepresentation {
        DataRepresentation<EncorePicture>(contentType: .png, exporting: { picture in await MainActor.run { ImageRenderer(content: picture.value).uiImage?.pngData() ?? Data() } },
                                          importing: { EncorePicture(value: Image(uiImage: UIImage(data: $0) ?? UIImage())) })
    }
}

public struct EncoreDate: Strideable {
    var value: Date
    public static func == (a: Self, b: Self) -> Bool { a.value == b.value }
    public static func < (a: Self, b: Self) -> Bool { a.value < b.value }
    public func distance(to other: Self) -> TimeInterval { other.value.timeIntervalSince(value) }
    public func advanced(by n: TimeInterval) -> Self { Self(value: value.addingTimeInterval(n)) }
}
// Equal ones are to have the same number, and iOS 15 does not show what is in one: all have the same.
public struct EncoreAttributes: Hashable {
    let value: AttributeContainer
    public static func == (a: Self, b: Self) -> Bool { a.value == b.value }
    public func hash(into hasher: inout Hasher) {}
}
public struct EncoreTime: Hashable {
    let value: CMTime
    public static func == (a: Self, b: Self) -> Bool { a.value == b.value }
    public func hash(into hasher: inout Hasher) {
        guard value.isNumeric else { hasher.combine(value.flags.rawValue); return }
        hasher.combine(value.seconds)                   // equal times can have different scales
    }
}
public struct EncoreTimeRange: Hashable {
    let value: CMTimeRange
    public static func == (a: Self, b: Self) -> Bool { a.value == b.value }
    public func hash(into hasher: inout Hasher) { EncoreTime(value: value.start).hash(into: &hasher); EncoreTime(value: value.duration).hash(into: &hasher) }
}
// A number, as this format writes it, in a regular expression.
public struct EncoreFloatFormat<Value: BinaryFloatingPoint> { let value: FloatingPointFormatStyle<Value> }
extension EncoreFloatFormat: CustomConsumingRegexComponent {
    public typealias RegexOutput = Value
    public func consuming(_ input: String, startingAt index: String.Index, in bounds: Range<String.Index>) throws -> (upperBound: String.Index, output: Value)? {
        let part = input[index..<bounds.upperBound].prefix { $0.isNumber || ".,'+-\u{2212}\u{a0}\u{202f}\u{66b}\u{66c}eE% ".contains($0) }
        var end = part.endIndex
        while end > index {
            if let number = try? FloatingPointParseStrategy(format: value, lenient: false).parse(String(input[index..<end])) { return (end, number) }
            end = input.index(before: end)
        }
        return nil
    }
}
#endif
