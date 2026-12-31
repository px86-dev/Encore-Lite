import Foundation

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fatalError("CHECK FAILED: \(message)")
    }
}

final class SortItem: NSObject {
    @objc var name: String
    @objc var rank: Int

    init(name: String, rank: Int) {
        self.name = name
        self.rank = rank
    }
}

@main
struct ComparisonChecks {
    static func main() throws {
        // SortOrder
        check(Encore13::SortOrder.forward == .forward, "forward equals itself")
        check(Encore13::SortOrder.reverse != .forward, "reverse differs from forward")
        let orderData = try JSONEncoder().encode(Encore13::SortOrder.reverse)
        let decodedOrder = try JSONDecoder().decode(Encore13::SortOrder.self, from: orderData)
        check(decodedOrder == .reverse, "SortOrder codable roundtrip")

        // ComparableComparator
        var comparable = Encore13::ComparableComparator<Int>(order: .forward)
        check(comparable.compare(1, 2) == .orderedAscending, "forward less")
        check(comparable.compare(2, 1) == .orderedDescending, "forward greater")
        check(comparable.compare(2, 2) == .orderedSame, "forward equal")
        comparable.order = .reverse
        check(comparable.compare(1, 2) == .orderedDescending, "reverse less becomes greater")
        check(comparable.compare(2, 1) == .orderedAscending, "reverse greater becomes less")
        check(comparable.compare(2, 2) == .orderedSame, "reverse equal")
        check(Encore13::ComparableComparator<Int>(order: .reverse) == comparable, "comparator equality")

        // String.StandardComparator
        let lexical = String.Encore13::StandardComparator.lexical
        check(lexical.compare("a", "b") == .orderedAscending, "lexical less")
        check(lexical.compare("b", "a") == .orderedDescending, "lexical greater")
        check(lexical.compare("same", "same") == .orderedSame, "lexical equal")
        check(lexical.compare("A", "a") != .orderedSame, "lexical is case-sensitive")

        var reverseLexical = lexical
        reverseLexical.order = .reverse
        check(reverseLexical.compare("a", "b") == .orderedDescending, "reverse lexical less")
        check(reverseLexical.compare("b", "a") == .orderedAscending, "reverse lexical greater")
        check(reverseLexical != lexical, "order participates in equality")
        check(String.Encore13::StandardComparator(lexical, order: .reverse) == reverseLexical,
              "copying a comparator preserves its base")

        let localized = String.Encore13::StandardComparator.localized
        check(localized.compare("a", "B") == "a".localizedCompare("B"), "localized uses localizedCompare")

        let localizedStandard = String.Encore13::StandardComparator.localizedStandard
        check(localizedStandard.compare("file2", "file10") == "file2".localizedStandardCompare("file10"),
              "localizedStandard uses localizedStandardCompare")
        check(localizedStandard.compare("b", "a") == .orderedDescending, "localizedStandard compares descending")

        let comparatorData = try JSONEncoder().encode(reverseLexical)
        let decodedComparator = try JSONDecoder().decode(String.Encore13::StandardComparator.self, from: comparatorData)
        check(decodedComparator == reverseLexical, "StandardComparator codable roundtrip")

        // SortDescriptor from NSSortDescriptor, ordering, and back to NSSortDescriptor.
        let first = SortItem(name: "beta", rank: 2)
        let second = SortItem(name: "Alpha", rank: 1)

        let ascendingNS = NSSortDescriptor(key: "name", ascending: true)
        let ascending = Encore13::SortDescriptor(ascendingNS, comparing: SortItem.self)!
        check(ascending.order == .forward, "ascending NSSortDescriptor maps to forward")
        check(ascending.compare(first, second) == .orderedDescending, "ascending descriptor compares names")
        check(ascending.compare(second, first) == .orderedAscending, "ascending descriptor compares reversed names")

        let descendingNS = NSSortDescriptor(key: "name", ascending: false)
        let descending = Encore13::SortDescriptor(descendingNS, comparing: SortItem.self)!
        check(descending.order == .reverse, "descending NSSortDescriptor maps to reverse")
        check(descending.compare(first, second) == .orderedAscending, "descending descriptor compares names")
        check(descending.compare(second, first) == .orderedDescending, "descending descriptor compares reversed names")

        var toggled = descending
        toggled.order = .forward
        check(toggled.compare(first, second) == .orderedDescending, "changing order changes comparison")
        check(toggled.order == .forward, "order is mutable")

        let bridgedAscending = NSSortDescriptor(ascending)
        check(bridgedAscending.ascending, "bridged ascending descriptor stays ascending")
        check(bridgedAscending.key == "name", "bridged descriptor keeps its key")
        check(bridgedAscending.compare(first, to: second) == ascending.compare(first, second),
              "ascending bridge does not reverse twice")

        let bridgedDescending = NSSortDescriptor(descending)
        check(!bridgedDescending.ascending, "bridged descending descriptor stays descending")
        check(bridgedDescending.compare(first, to: second) == descending.compare(first, second),
              "descending bridge does not reverse twice")
        let sorted = ([first, second] as NSArray).sortedArray(using: [bridgedDescending]) as? [SortItem] ?? []
        check(sorted.map(\.name) == ["beta", "Alpha"], "bridged descriptor sorts in reverse order")

        let ranked = Encore13::SortDescriptor(NSSortDescriptor(key: "rank", ascending: true), comparing: SortItem.self)!
        check(ranked.compare(first, second) == .orderedDescending, "integer key comparison works")

        let localizedNS = NSSortDescriptor(key: "name", ascending: true,
                                           selector: #selector(NSString.localizedStandardCompare(_:)))
        let localizedDescriptor = Encore13::SortDescriptor(localizedNS, comparing: SortItem.self)!
        let bridgedLocalized = NSSortDescriptor(localizedDescriptor)
        check(bridgedLocalized.compare(first, to: second) == localizedDescriptor.compare(first, second),
              "selector bridge avoids double reversing")

        let descriptorData = try JSONEncoder().encode(descending)
        let decodedDescriptor = try JSONDecoder().decode(Encore13::SortDescriptor<SortItem>.self, from: descriptorData)
        check(decodedDescriptor.order == .reverse, "SortDescriptor codable preserves order")
        check(decodedDescriptor.compare(first, second) == descending.compare(first, second),
              "SortDescriptor codable preserves comparison")

        // String.LocalizationValue and String(localized:).
        let plain = String.Encore13::LocalizationValue("Plain text")
        check(String(localized: plain) == "Plain text", "plain localization fallback")
        let percentPlain = String.Encore13::LocalizationValue("100% plain")
        check(String(localized: percentPlain) == "100% plain", "plain percent stays literal")

        let name = "Ada"
        let count = 3
        let greeting: String.Encore13::LocalizationValue = "Hello, \(name)!"
        check(String(localized: greeting) == "Hello, Ada!", "string interpolation")
        let countText: String.Encore13::LocalizationValue = "Count: \(count), \(count)"
        check(String(localized: countText) == "Count: 3, 3", "integer interpolation")
        let percentText: String.Encore13::LocalizationValue = "Progress: \(count)%"
        check(String(localized: percentText) == "Progress: 3%", "percent literal next to interpolation")
        let decimalText: String.Encore13::LocalizationValue = "Value \(3.5)"
        check(String(localized: decimalText, locale: Locale(identifier: "fr_FR")) == "Value 3,5",
              "locale formats decimal interpolation")
        let sameA: String.Encore13::LocalizationValue = "Count: \(count)"
        let sameB: String.Encore13::LocalizationValue = "Count: \(count)"
        let other: String.Encore13::LocalizationValue = "Count: \(4)"
        check(sameA == sameB && sameA != other, "LocalizationValue equality compares key and arguments")

        let base = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("encore-comparison-\(UUID().uuidString).bundle")
        defer { try? FileManager.default.removeItem(at: base) }
        let contents = base.appendingPathComponent("Contents")
        let resources = contents.appendingPathComponent("Resources")
        let english = resources.appendingPathComponent("en.lproj")
        try FileManager.default.createDirectory(at: english, withIntermediateDirectories: true)
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
        <key>CFBundleIdentifier</key><string>encore.comparison.test</string>
        <key>CFBundleDevelopmentRegion</key><string>en</string>
        <key>CFBundlePackageType</key><string>BNDL</string>
        <key>CFBundleName</key><string>Comparison</string>
        </dict></plist>
        """
        try plist.write(to: contents.appendingPathComponent("Info.plist"), atomically: true, encoding: .utf8)
        let strings = """
        "Hello, %@!" = "Hi, %1$@!";
        "%lld items, 100%% done" = "%lld Artikel, 100%%";
        "Progress: %lld%%" = "Fortschritt: %lld%%";
        "Value %lf" = "Valeur %lf";
        """
        try strings.write(to: english.appendingPathComponent("Localizable.strings"), atomically: true, encoding: .utf8)
        let tableStrings = "\"Only table\" = \"Tabelle\";\n"
        try tableStrings.write(to: english.appendingPathComponent("Other.strings"), atomically: true, encoding: .utf8)
        guard let bundle = Bundle(path: base.path) else {
            fatalError("CHECK FAILED: could not load temporary bundle")
        }

        let localizedGreeting = String(localized: greeting, table: nil, bundle: bundle,
                                       locale: Locale(identifier: "en"), comment: nil)
        check(localizedGreeting == "Hi, Ada!", "bundle lookup with positional interpolation")
        let itemsValue: String.Encore13::LocalizationValue = "\(count) items, 100% done"
        let localizedItems = String(localized: itemsValue, table: nil, bundle: bundle,
                                    locale: Locale(identifier: "en"), comment: nil)
        check(localizedItems == "3 Artikel, 100%", "bundle lookup formats integer and literal percent")
        let localizedPercent = String(localized: percentText, table: nil, bundle: bundle,
                                      locale: Locale(identifier: "en"), comment: nil)
        check(localizedPercent == "Fortschritt: 3%", "bundle lookup keeps interpolated percent literal")
        let localizedDecimal = String(localized: decimalText, table: nil, bundle: bundle,
                                      locale: Locale(identifier: "fr_FR"), comment: nil)
        check(localizedDecimal == "Valeur 3,5", "bundle lookup formats decimals with the supplied locale")
        let onlyTable = String.Encore13::LocalizationValue("Only table")
        let tableValue = String(localized: onlyTable, table: "Other", bundle: bundle,
                                locale: Locale(identifier: "en"), comment: nil)
        check(tableValue == "Tabelle", "bundle lookup honors the table parameter")
        let missingKey: String.Encore13::LocalizationValue = "Missing \(name)"
        let fallbackDefault = String(localized: "Absent key", defaultValue: missingKey, table: nil,
                                     bundle: bundle, locale: Locale(identifier: "en"), comment: nil)
        check(fallbackDefault == "Missing Ada", "default value formats when key is absent")

        // NumberFormatStyleConfiguration value symbols.
        let grouping = Encore13::NumberFormatStyleConfiguration.Grouping.automatic
        check(grouping == .automatic && grouping != .never, "Grouping automatic value")
        check(grouping.description == "automatic", "Grouping description")
        let signAlways = Encore13::NumberFormatStyleConfiguration.SignDisplayStrategy.always(includingZero: true)
        check(signAlways == .always(includingZero: true), "SignDisplayStrategy always equality")
        check(signAlways != .never && signAlways != .automatic, "SignDisplayStrategy values differ")
        check(Encore13::NumberFormatStyleConfiguration.Precision.significantDigits(2)
              == .significantDigits(2), "Precision significant digits equality")
        check(Encore13::NumberFormatStyleConfiguration.Precision.fractionLength(2)
              != .fractionLength(3), "Precision fraction length inequality")
        check(Encore13::NumberFormatStyleConfiguration.Notation.compactName != .scientific, "Notation values differ")
        check(Encore13::NumberFormatStyleConfiguration.DecimalSeparatorDisplayStrategy.always != .automatic,
              "Decimal separator values differ")
        let groupingData = try JSONEncoder().encode(grouping)
        let decodedGrouping = try JSONDecoder().decode(Encore13::NumberFormatStyleConfiguration.Grouping.self,
                                                       from: groupingData)
        check(decodedGrouping == grouping, "Grouping codable roundtrip")

        // MeasurementFormatUnitUsage value symbols.
        let generalLength: Encore13::MeasurementFormatUnitUsage<UnitLength> = .general
        check(generalLength == .general, "general measurement usage")
        check(generalLength != .person, "length usage values differ")
        check(Encore13::MeasurementFormatUnitUsage<UnitLength>.personHeight
              != Encore13::MeasurementFormatUnitUsage<UnitLength>.road, "length usages differ")
        check(Encore13::MeasurementFormatUnitUsage<UnitTemperature>.weather != .person,
              "temperature usage values differ")
        check(Encore13::MeasurementFormatUnitUsage<UnitPressure>.barometric != .general,
              "pressure usage values differ")
        check(Encore13::MeasurementFormatUnitUsage<UnitSpeed>.wind != .general, "speed usage values differ")

        print("ComparisonChecks passed")
    }
}
