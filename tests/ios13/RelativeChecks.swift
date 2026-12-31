import Foundation

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fatalError("CHECK FAILED: \(message)")
    }
}

func roundTrip<T: Codable & Equatable>(_ value: T) throws -> T {
    let data = try JSONEncoder().encode(value)
    return try JSONDecoder().decode(T.self, from: data)
}

func formatWith<S: FormatStyle>(_ style: S, _ input: S.FormatInput) -> S.FormatOutput {
    style.format(input)
}

@main
struct RelativeChecks {
    static func main() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let locale = Locale(identifier: "en_US")
        let french = Locale(identifier: "fr_FR")
        let buddhist = Calendar(identifier: .buddhist)

        let units: [Date.Encore13::RelativeFormatStyle.UnitsStyle] = [.wide, .spellOut, .abbreviated, .narrow]
        check(Set(units).count == 4, "relative units styles are distinct")
        for unit in units {
            let decoded = try roundTrip(unit)
            check(decoded == unit, "relative units style codable roundtrip")
        }

        let presentations: [Date.Encore13::RelativeFormatStyle.Presentation] = [.numeric, .named]
        check(Set(presentations).count == 2, "relative presentations are distinct")
        for presentation in presentations {
            let decoded = try roundTrip(presentation)
            check(decoded == presentation, "relative presentation codable roundtrip")
        }

        let style = Date.Encore13::RelativeFormatStyle(
            presentation: .named,
            unitsStyle: .abbreviated,
            locale: locale,
            calendar: calendar,
            capitalizationContext: .standalone
        )
        check(style.presentation == .named, "relative presentation stored")
        check(style.unitsStyle == .abbreviated, "relative units style stored")
        check(style.locale == locale, "relative locale stored")
        check(style.calendar == calendar, "relative calendar stored")
        check(style.capitalizationContext == .standalone, "relative capitalization context stored")

        let decodedStyle = try roundTrip(style)
        check(decodedStyle == style, "relative style codable roundtrip")
        check(decodedStyle.hashValue == style.hashValue, "relative style hashable")
        check(style != style.locale(french), "relative locale modifier changes equality")

        let localized = style.locale(french)
        check(localized.locale == french, "relative locale modifier sets locale")
        check(localized.presentation == style.presentation && localized.unitsStyle == style.unitsStyle, "relative locale modifier preserves other fields")
        check(style.locale == locale, "relative locale modifier copies style")

        let relativeStatic: Date.Encore13::RelativeFormatStyle = .relative(presentation: .numeric, unitsStyle: .spellOut)
        check(relativeStatic.presentation == .numeric, "relative static helper sets presentation")
        check(relativeStatic.unitsStyle == .spellOut, "relative static helper sets units style")

        let relativeTarget = Date().addingTimeInterval(5 * 3600 + 20 * 60)
        for (unitStyle, formatterStyle) in [
            (Date.Encore13::RelativeFormatStyle.UnitsStyle.wide, RelativeDateTimeFormatter.UnitsStyle.full),
            (.spellOut, .spellOut),
            (.abbreviated, .short),
            (.narrow, .abbreviated)
        ] {
            let candidate = Date.Encore13::RelativeFormatStyle(
                presentation: .named,
                unitsStyle: unitStyle,
                locale: locale,
                calendar: calendar,
                capitalizationContext: .standalone
            )
            let formatter = RelativeDateTimeFormatter()
            formatter.locale = locale
            formatter.calendar = calendar
            formatter.dateTimeStyle = .named
            formatter.unitsStyle = formatterStyle
            formatter.formattingContext = .standalone
            let expected = formatter.localizedString(for: relativeTarget, relativeTo: Date())
            let formatted = candidate.format(relativeTarget)
            check(!formatted.isEmpty, "relative style formats non-empty output")
            check(formatted == expected, "relative style matches configured RelativeDateTimeFormatter: \(formatted) != \(expected)")
            check(formatWith(candidate, relativeTarget) == formatted, "relative FormatStyle conformance")
        }

        let fields: [Date.Encore13::ComponentsFormatStyle.Field] = [.year, .month, .week, .day, .hour, .minute, .second]
        check(Set(fields).count == 7, "components fields are distinct")
        for field in fields {
            let decoded = try roundTrip(field)
            check(decoded == field, "components field codable roundtrip")
        }

        let styles: [Date.Encore13::ComponentsFormatStyle.Style] = [.wide, .abbreviated, .condensedAbbreviated, .narrow, .spellOut]
        check(Set(styles).count == 5, "components styles are distinct")
        for componentStyle in styles {
            let decoded = try roundTrip(componentStyle)
            check(decoded == componentStyle, "components style codable roundtrip")
        }

        let hourMinuteSecond: Set<Date.Encore13::ComponentsFormatStyle.Field> = [.hour, .minute, .second]
        let components = Date.Encore13::ComponentsFormatStyle(
            style: .abbreviated,
            locale: locale,
            calendar: calendar,
            fields: hourMinuteSecond
        )
        check(components.style == .abbreviated, "components style stored")
        check(components.fields == hourMinuteSecond, "components fields stored")
        check(components.locale == locale, "components locale stored")
        check(components.calendar == calendar, "components calendar stored")

        let decodedComponents = try roundTrip(components)
        check(decodedComponents == components, "components style codable roundtrip")
        check(decodedComponents.hashValue == components.hashValue, "components style hashable")

        let modified = components.locale(french).calendar(buddhist)
        check(modified.locale == french, "components locale modifier sets locale")
        check(modified.calendar == buddhist, "components calendar modifier sets calendar")
        check(modified.style == components.style && modified.fields == components.fields, "component modifiers preserve other fields")
        check(components.locale == locale && components.calendar == calendar, "component modifiers copy style")

        let componentsStatic: Date.Encore13::ComponentsFormatStyle = .components(style: .abbreviated, fields: hourMinuteSecond)
        check(componentsStatic.style == .abbreviated, "components static helper sets style")
        check(componentsStatic.fields == hourMinuteSecond, "components static helper sets fields")
        let timeDuration: Date.Encore13::ComponentsFormatStyle = .timeDuration
        check(timeDuration.style == .abbreviated, "timeDuration style")
        check(timeDuration.fields == hourMinuteSecond, "timeDuration fields")

        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let end = start.addingTimeInterval(3661)
        for (componentStyle, formatterStyle) in [
            (Date.Encore13::ComponentsFormatStyle.Style.wide, DateComponentsFormatter.UnitsStyle.full),
            (.abbreviated, .abbreviated),
            (.condensedAbbreviated, .short),
            (.narrow, .abbreviated),
            (.spellOut, .spellOut)
        ] {
            let candidate = Date.Encore13::ComponentsFormatStyle(
                style: componentStyle,
                locale: locale,
                calendar: calendar,
                fields: hourMinuteSecond
            )
            let formatter = DateComponentsFormatter()
            var localized = calendar
            localized.locale = locale
            formatter.calendar = localized
            formatter.allowedUnits = [.hour, .minute, .second]
            formatter.unitsStyle = formatterStyle
            let expected = formatter.string(from: start, to: end) ?? ""
            let formatted = candidate.format(start..<end)
            check(!formatted.isEmpty, "components style formats non-empty output")
            check(formatted == expected, "components style matches configured DateComponentsFormatter: \(formatted) != \(expected)")
            check(formatWith(candidate, start..<end) == formatted, "components FormatStyle conformance")
        }

        let defaultComponents = Date.Encore13::ComponentsFormatStyle(style: .wide, locale: locale, calendar: calendar)
        check(defaultComponents.fields == nil, "components fields default to nil")
        check(!defaultComponents.format(start..<end).isEmpty, "components nil fields formats all units")

        print("RelativeChecks passed")
    }
}
