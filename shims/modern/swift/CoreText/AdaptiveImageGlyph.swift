// AttributedString.AdaptiveImageGlyph (Genmoji image content) in module CoreText. Backed by the
// ObjC class CTAdaptiveImageGlyph of graphics/CoreTextModern.m; the Swift value keeps the three
// strings/data of iOS 27 (imageContent, contentIdentifier, contentDescription).
import Foundation
import UniformTypeIdentifiers

#if ENCORE_CORETEXT_ATTRS
@_silgen_name("encore_native_glyph17")
private func makeGlyph17(_ bytes: UnsafeRawPointer) -> UnsafeRawPointer?
#endif

extension AttributedString {
    public struct AdaptiveImageGlyph: Codable, Hashable, Equatable, Sendable {
        public init(imageContent: Data) {
            self.imageContent = imageContent
            var identifier = "", description = ""
            if let glyph = AdaptiveImageGlyph.makeNative(imageContent) {
                identifier = glyph.value(forKey: "contentIdentifier") as? String ?? ""
                description = glyph.value(forKey: "contentDescription") as? String ?? ""
            }
            contentIdentifier = identifier
            contentDescription = description
        }

        public let imageContent: Data
        public let contentIdentifier: String
        public let contentDescription: String

        public static var contentType: UTType { UTType.heic }

        public static func == (a: AdaptiveImageGlyph, b: AdaptiveImageGlyph) -> Bool {
            a.imageContent == b.imageContent && a.contentIdentifier == b.contentIdentifier && a.contentDescription == b.contentDescription
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(imageContent, forKey: .imageContent)
            try container.encode(contentIdentifier, forKey: .contentIdentifier)
            try container.encode(contentDescription, forKey: .contentDescription)
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(imageContent)
            hasher.combine(contentIdentifier)
            hasher.combine(contentDescription)
        }

        public var hashValue: Int { var hasher = Hasher(); hash(into: &hasher); return hasher.finalize() }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            imageContent = try container.decode(Data.self, forKey: .imageContent)
            contentIdentifier = try container.decode(String.self, forKey: .contentIdentifier)
            contentDescription = try container.decode(String.self, forKey: .contentDescription)
        }

        enum CodingKeys: CodingKey {
            case imageContent
            case contentIdentifier
            case contentDescription
        }

        /// A new CTAdaptiveImageGlyph (ObjC) for the content, nil for unusable content.
        static func makeNative(_ content: Data) -> NSObject? {
            #if ENCORE_CORETEXT_ATTRS
            let data = content as NSData
            return withExtendedLifetime(data) {
                guard let raw = makeGlyph17(Unmanaged.passUnretained(data).toOpaque()) else { return nil }
                return Unmanaged<NSObject>.fromOpaque(raw).takeRetainedValue()
            }
            #else
            guard let cls = NSClassFromString("CTAdaptiveImageGlyph") as? NSObject.Type else { return nil }
            let object = cls.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() as? NSObject
            let result = object?.perform(NSSelectorFromString("initWithImageContent:"), with: content as NSData)
            return result?.takeRetainedValue() as? NSObject
            #endif
        }
    }
}

/// Target of the CTAdaptiveImageGlyph._adaptiveImageGlyph(convertingFrom:) thunk in
/// graphics/CoreTextModern.m: takes the address of an AdaptiveImageGlyph and returns a +1
/// CTAdaptiveImageGlyph (NULL when the content is not usable).
@_cdecl("encore_ct_make_glyph")
public func _encoreMakeCTAdaptiveImageGlyph(_ glyph: UnsafeRawPointer) -> UnsafeMutableRawPointer? {
    let value = glyph.assumingMemoryBound(to: AttributedString.AdaptiveImageGlyph.self).pointee
    guard let native = AttributedString.AdaptiveImageGlyph.makeNative(value.imageContent) else { return nil }
    return Unmanaged.passRetained(native).toOpaque()
}
