import AppIntents
import Foundation
import CoreSpotlight
import UniformTypeIdentifiers

extension DisplayRepresentation {
    // The iOS 16 display object has no synonym field.
    @_silgen_name("$s10AppIntents21DisplayRepresentationV5title8subtitle5image8synonymsAC10Foundation23LocalizedStringResourceV_AJSgAC5ImageVSgSayAJGtcfC")
    public init(encoreTitle title: LocalizedStringResource, subtitle: LocalizedStringResource?,
                image: Image?, synonyms: [LocalizedStringResource]) {
        self.init(title: title, subtitle: subtitle, image: image)
    }
    // Set after the object is made as well (Forza Live, issue 281). Other words that Siri could find it by; iOS 16 has no place for them.
    public var encoreSynonyms: [LocalizedStringResource] { get { [] } set {} }
}
extension TypeDisplayRepresentation {
    public var encoreSynonyms: [LocalizedStringResource] { get { [] } set {} }
}

extension IndexedEntity {
    public var encoreDefaultAttributeSet: CSSearchableItemAttributeSet {
        @_silgen_name("$s10AppIntents13IndexedEntityPAAE19defaultAttributeSetSo016CSSearchableItemfG0Cvg")
        get {
            let attributes = CSSearchableItemAttributeSet(contentType: .item)
            let display = displayRepresentation
            attributes.title = String(localized: display.title)
            if let subtitle = display.subtitle {
                attributes.contentDescription = String(localized: subtitle)
            }
            return attributes
        }
    }
}

extension AssistantSchemaEnum {
    public static var encoreTypeDisplay: TypeDisplayRepresentation {
        @_silgen_name("$s10AppIntents19AssistantSchemaEnumPAAE25typeDisplayRepresentationAA04TypegH0VvgZ")
        get { TypeDisplayRepresentation(name: "\(String(describing: Self.self))") }
    }
}
extension AssistantSchemaEntity {
    public static var encoreTypeDisplay: TypeDisplayRepresentation {
        @_silgen_name("$s10AppIntents21AssistantSchemaEntityPAAE25typeDisplayRepresentationAA04TypegH0VvgZ")
        get { TypeDisplayRepresentation(name: "\(String(describing: Self.self))") }
    }
}

extension EntityProperty where Value.ValueType == IntentPerson {
    @_silgen_name("$s10AppIntents14EntityPropertyCA2A12IntentPersonV9ValueTypeRtzrlEACyxGycfC")
    public convenience init(encorePerson: Void = ()) {
        self.init(title: "Person")
    }
}
