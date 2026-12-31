// UniformTypeIdentifiers seam for iOS 13: UTType on the MobileCoreServices UTI functions.
import Foundation
#if os(macOS)
import CoreServices
#else
import MobileCoreServices
#endif

public struct UTType: Hashable, Codable, Sendable {
    public let identifier: String
    private let declaredSupertypes: [String]

    private init(identifier: String, declaredSupertypes: [String]) {
        self.identifier = identifier
        self.declaredSupertypes = declaredSupertypes
    }

    public init?(_ identifier: String) {
        guard UTTypeIsDeclared(identifier as CFString) || UTTypeIsDynamic(identifier as CFString) else {
            return nil
        }
        self.init(identifier: identifier, declaredSupertypes: [])
    }

    public init?(filenameExtension: String, conformingTo supertype: UTType = .data) {
        guard !filenameExtension.isEmpty,
              let identifier = Self.createIdentifier(
                  tagClass: kUTTagClassFilenameExtension,
                  tag: filenameExtension,
                  conformingTo: supertype.identifier
              ) else {
            return nil
        }
        self.init(identifier: identifier, declaredSupertypes: Self.supertypes(of: supertype))
    }

    public init?(mimeType: String, conformingTo supertype: UTType = .data) {
        guard !mimeType.isEmpty,
              let identifier = Self.createIdentifier(
                  tagClass: kUTTagClassMIMEType,
                  tag: mimeType,
                  conformingTo: supertype.identifier
              ) else {
            return nil
        }
        self.init(identifier: identifier, declaredSupertypes: Self.supertypes(of: supertype))
    }

    public init(exportedAs identifier: String, conformingTo parentType: UTType? = nil) {
        self.init(identifier: identifier, declaredSupertypes: Self.supertypes(of: parentType))
    }

    public init(importedAs identifier: String, conformingTo parentType: UTType? = nil) {
        self.init(identifier: identifier, declaredSupertypes: Self.supertypes(of: parentType))
    }

    public var preferredFilenameExtension: String? {
        Self.preferredTag(for: identifier, tagClass: kUTTagClassFilenameExtension)
    }

    public var preferredMIMEType: String? {
        Self.preferredTag(for: identifier, tagClass: kUTTagClassMIMEType)
    }

    public var isDeclared: Bool {
        UTTypeIsDeclared(identifier as CFString)
    }

    public var isDynamic: Bool {
        UTTypeIsDynamic(identifier as CFString)
    }

    public var isPublic: Bool {
        identifier.hasPrefix("public.")
    }

    public func conforms(to type: UTType) -> Bool {
        if self == type {
            return true
        }
        if UTTypeConformsTo(identifier as CFString, type.identifier as CFString) {
            return true
        }
        for supertype in declaredSupertypes {
            if Self.identifiersEqual(supertype, type.identifier)
                || UTTypeConformsTo(supertype as CFString, type.identifier as CFString) {
                return true
            }
        }
        return false
    }

    public static func == (lhs: UTType, rhs: UTType) -> Bool {
        identifiersEqual(lhs.identifier, rhs.identifier)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(identifier.lowercased())
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(identifier)
    }

    private enum CodingKeys: String, CodingKey { case identifier }

    public init(from decoder: Decoder) throws {
        // Apple emits keyed records for some constants and strings for custom types.
        let container = try decoder.singleValueContainer()
        let identifier: String
        if let raw = try? container.decode(String.self) {
            identifier = raw
        } else {
            identifier = try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .identifier)
        }
        guard Self.isValidIdentifier(identifier) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid uniform type identifier: \(identifier)"
            )
        }
        self.init(identifier: identifier, declaredSupertypes: [])
    }

    private static func identifiersEqual(_ lhs: String, _ rhs: String) -> Bool {
        UTTypeEqual(lhs as CFString, rhs as CFString)
    }

    private static func supertypes(of parent: UTType?) -> [String] {
        guard let parent = parent else { return [] }
        return [parent.identifier] + parent.declaredSupertypes
    }

    private static func createIdentifier(tagClass: CFString, tag: String, conformingTo parent: String) -> String? {
        let value = UTTypeCreatePreferredIdentifierForTag(tagClass, tag as CFString, parent as CFString)
        return takeRetained(value)
    }

    private static func preferredTag(for identifier: String, tagClass: CFString) -> String? {
        let value = UTTypeCopyPreferredTagWithClass(identifier as CFString, tagClass)
        return takeRetained(value)
    }

    private static func takeRetained(_ value: Unmanaged<CFString>?) -> String? {
        guard let value = value else { return nil }
        return value.takeRetainedValue() as String
    }

    private static func isValidIdentifier(_ identifier: String) -> Bool {
        guard !identifier.isEmpty,
              identifier.contains("."),
              !identifier.hasPrefix("."),
              !identifier.hasSuffix(".") else {
            return false
        }
        return identifier.unicodeScalars.allSatisfy { scalar in
            switch scalar.value {
            case 45, 46, 48...57, 65...90, 97...122:
                return true
            default:
                return false
            }
        }
    }

    private static func constant(_ identifier: String, _ parent: UTType? = nil) -> UTType {
        UTType(identifier: identifier, declaredSupertypes: supertypes(of: parent))
    }

    public static var item: UTType { constant("public.item") }
    public static var content: UTType { constant("public.content", item) }
    public static var data: UTType { constant("public.data", item) }
    public static var json: UTType { constant("public.json", text) }
    public static var text: UTType { constant("public.text", data) }
    public static var image: UTType { constant("public.image", data) }
    public static var archive: UTType { constant("public.archive", data) }
    public static var rawImage: UTType { constant("public.rawImage", image) }

    public static var directory: UTType { constant("public.directory", item) }
    public static var folder: UTType { constant("public.folder", directory) }
    public static var symbolicLink: UTType { constant("public.symbolic-link", item) }
    public static var aliasFile: UTType { constant("com.apple.alias-file", data) }
    public static var executable: UTType { constant("public.executable", data) }
    public static var unixExecutable: UTType { constant("public.unix-executable", executable) }
    public static var mountPoint: UTType { constant("public.mount-point", item) }
    public static var volume: UTType { constant("public.volume", item) }
    public static var diskImage: UTType { constant("public.disk-image", data) }
    public static var package: UTType { constant("com.apple.package", directory) }
    public static var bundle: UTType { constant("com.apple.bundle", package) }
    public static var pluginBundle: UTType { constant("com.apple.plugin", bundle) }
    public static var framework: UTType { constant("com.apple.framework", bundle) }
    public static var application: UTType { constant("com.apple.application", bundle) }
    public static var applicationBundle: UTType { constant("com.apple.application-bundle", application) }
    public static var url: UTType { constant("public.url", data) }
    public static var fileURL: UTType { constant("public.file-url", url) }
    public static var urlBookmarkData: UTType { constant("public.url-bookmark-data", data) }
    public static var bookmark: UTType { constant("public.bookmark", data) }

    public static var plainText: UTType { constant("public.plain-text", text) }
    public static var utf8PlainText: UTType { constant("public.utf8-plain-text", plainText) }
    public static var utf16PlainText: UTType { constant("public.utf16-plain-text", plainText) }
    public static var html: UTType { constant("public.html", text) }
    public static var xml: UTType { constant("public.xml", text) }
    public static var rtf: UTType { constant("public.rtf", text) }
    public static var css: UTType { constant("public.css", text) }
    public static var yaml: UTType { constant("public.yaml", text) }
    public static var propertyList: UTType { constant("com.apple.property-list", data) }
    public static var xmlPropertyList: UTType { constant("com.apple.xml-property-list", propertyList) }
    public static var binaryPropertyList: UTType { constant("com.apple.binary-property-list", propertyList) }
    public static var pdf: UTType { constant("com.adobe.pdf", data) }
    public static var webArchive: UTType { constant("com.apple.webarchive", data) }
    public static var sourceCode: UTType { constant("public.source-code", text) }
    public static var swiftSource: UTType { constant("public.swift-source", sourceCode) }
    public static var script: UTType { constant("public.script", text) }
    public static var shellScript: UTType { constant("public.shell-script", script) }

    public static var jpeg: UTType { constant("public.jpeg", image) }
    public static var png: UTType { constant("public.png", image) }
    public static var gif: UTType { constant("com.compuserve.gif", image) }
    public static var tiff: UTType { constant("public.tiff", image) }
    public static var bmp: UTType { constant("com.microsoft.bmp", image) }
    public static var ico: UTType { constant("com.microsoft.ico", image) }
    public static var svg: UTType { constant("public.svg-image", image) }
    public static var heic: UTType { constant("public.heic", image) }
    public static var heif: UTType { constant("public.heif", image) }
    public static var livePhoto: UTType { constant("com.apple.live-photo", image) }
    public static var webP: UTType { constant("org.webmproject.webp", image) }

    public static var audiovisualContent: UTType { constant("public.audiovisual-content", content) }
    public static var movie: UTType { constant("public.movie", audiovisualContent) }
    public static var video: UTType { constant("public.video", audiovisualContent) }
    public static var audio: UTType { constant("public.audio", audiovisualContent) }
    public static var quickTimeMovie: UTType { constant("com.apple.quicktime-movie", movie) }
    public static var mpeg4Movie: UTType { constant("public.mpeg-4", movie) }
    public static var mpeg4Audio: UTType { constant("public.mpeg-4-audio", audio) }
    public static var mp3: UTType { constant("public.mp3", audio) }
    public static var wav: UTType { constant("com.microsoft.waveform-audio", audio) }
    public static var aiff: UTType { constant("public.aiff-audio", audio) }
    public static var midi: UTType { constant("public.midi-audio", audio) }

    public static var zip: UTType { constant("public.zip-archive", archive) }
    public static var gzip: UTType { constant("org.gnu.gnu-zip-archive", archive) }
    public static var bz2: UTType { constant("public.bzip2-archive", archive) }
    public static var tarArchive: UTType { constant("public.tar-archive", archive) }

    public static var spreadsheet: UTType { constant("public.spreadsheet", data) }
    public static var presentation: UTType { constant("public.presentation", data) }
    public static var database: UTType { constant("public.database", data) }
    public static var message: UTType { constant("public.message", data) }
    public static var contact: UTType { constant("public.contact", data) }
    public static var vCard: UTType { constant("public.vcard", contact) }
    public static var calendarEvent: UTType { constant("public.calendar-event", data) }
    public static var emailMessage: UTType { constant("public.email-message", message) }
    public static var font: UTType { constant("public.font", data) }
    public static var log: UTType { constant("public.log", text) }
    public static var epub: UTType { constant("org.idpf.epub-container", data) }
    public static var geoJSON: UTType { constant("public.geojson", json) }
}
