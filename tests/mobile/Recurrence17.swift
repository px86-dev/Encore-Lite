// Host unit tests for shims/missing/frameworks/Recurrence.swift (Calendar.RecurrenceRule backport).
// Compile with:
//   xcrun swiftc -parse-as-library -module-name EncoreRecurrence \
//     shims/missing/frameworks/Recurrence.swift tests/mobile/Recurrence17.swift -o check-recurrence
import Foundation

private typealias Rule = Calendar.EncoreRecurrence::RecurrenceRule

@main struct Recurrence17 {
    static func main() {
        let utc = TimeZone(secondsFromGMT: 0)!
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = utc

        var chinese = Calendar(identifier: .chinese)
        chinese.timeZone = utc

        func ymd(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 9) -> Date {
            gregorian.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: 0, second: 0))!
        }

        func tuples(_ dates: [Date]) -> [(Int, Int, Int)] {
            dates.map {
                let c = gregorian.dateComponents([.year, .month, .day], from: $0)
                return (c.year!, c.month!, c.day!)
            }
        }

        func expectDates(_ got: [Date], _ want: [(Int, Int, Int)], _ label: String) {
            let actual = tuples(got)
            precondition(
                actual.count == want.count && zip(actual, want).allSatisfy { $0 == $1 },
                "\(label): got \(actual), expected \(want)"
            )
        }

        // 1. Monthly: last day of month (-1) across a leap February, with end count.
        let monthLast = Rule.monthly(
            calendar: gregorian,
            end: .afterOccurrences(4),
            daysOfTheMonth: [-1]
        )
        expectDates(
            Array(monthLast.recurrences(of: ymd(2024, 1, 31))),
            [(2024, 1, 31), (2024, 2, 29), (2024, 3, 31), (2024, 4, 30)],
            "monthly last day"
        )

        // Monthly: anchor day 31 with .strict vs .previousTimePreservingSmallerComponents.
        let strict31 = Rule.monthly(
            calendar: gregorian,
            end: .afterOccurrences(3),
            matchingPolicy: .strict
        )
        expectDates(
            Array(strict31.recurrences(of: ymd(2024, 1, 31))),
            [(2024, 1, 31), (2024, 3, 31), (2024, 5, 31)],
            "monthly strict 31st"
        )

        let prev31 = Rule.monthly(
            calendar: gregorian,
            end: .afterOccurrences(4),
            matchingPolicy: .previousTimePreservingSmallerComponents
        )
        expectDates(
            Array(prev31.recurrences(of: ymd(2024, 1, 31))),
            [(2024, 1, 31), (2024, 2, 29), (2024, 3, 31), (2024, 4, 30)],
            "monthly previous 31st"
        )

        // 2. Yearly with end date.
        let yearlyEndDate = Rule.yearly(
            calendar: gregorian,
            end: .afterDate(ymd(2026, 6, 1, 0))
        )
        expectDates(
            Array(yearlyEndDate.recurrences(of: ymd(2024, 1, 15))),
            [(2024, 1, 15), (2025, 1, 15), (2026, 1, 15)],
            "yearly end date"
        )

        // 3. Weekdays: weekly .every and monthly .nth (positive and negative).
        let weeklyMW = Rule.weekly(
            calendar: gregorian,
            end: .afterOccurrences(4),
            weekdays: [.every(.monday), .every(.wednesday)]
        )
        expectDates(
            Array(weeklyMW.recurrences(of: ymd(2024, 1, 1))),
            [(2024, 1, 1), (2024, 1, 3), (2024, 1, 8), (2024, 1, 10)],
            "weekly mon/wed"
        )

        let monthlyNth = Rule.monthly(
            calendar: gregorian,
            end: .afterOccurrences(4),
            weekdays: [.nth(2, .tuesday), .nth(-1, .friday)]
        )
        expectDates(
            Array(monthlyNth.recurrences(of: ymd(2024, 1, 1))),
            [(2024, 1, 9), (2024, 1, 26), (2024, 2, 13), (2024, 2, 23)],
            "monthly nth weekdays"
        )

        // 4. daysOfTheYear across leap year (2024: 366 days) and non-leap year (2025: 365 days),
        // exercising both .yearly expansion and .daily ordinal day-of-year filtering (including -1).
        let yearDaysExpected = [
            (2024, 1, 1), (2024, 2, 29), (2024, 12, 31),
            (2025, 1, 1), (2025, 3, 1), (2025, 12, 31),
        ]
        let yearlyDays = Rule.yearly(
            calendar: gregorian,
            end: .afterOccurrences(6),
            daysOfTheYear: [1, 60, -1]
        )
        expectDates(
            Array(yearlyDays.recurrences(of: ymd(2024, 1, 1))),
            yearDaysExpected,
            "yearly daysOfTheYear"
        )

        let dailyDays = Rule(
            calendar: gregorian,
            frequency: .daily,
            end: .afterOccurrences(6),
            daysOfTheYear: [1, 60, -1]
        )
        expectDates(
            Array(dailyDays.recurrences(of: ymd(2024, 1, 1))),
            yearDaysExpected,
            "daily daysOfTheYear"
        )

        // 5. Leap-month matching in the Chinese lunisolar calendar (2023 has both month 2 and leap month 2).
        let chineseStart = ymd(2023, 1, 22, 12)
        let chineseYear2023 = ymd(2023, 1, 22, 0)..<ymd(2024, 2, 1, 0)

        let monthlyLeap2 = Rule.monthly(
            calendar: chinese,
            months: [.init(2, isLeap: true)],
            daysOfTheMonth: [1]
        )
        let leapMonthHits = Array(monthlyLeap2.recurrences(of: chineseStart, in: chineseYear2023))
        precondition(leapMonthHits.count == 1, "monthly leap month 2: expected 1 hit, got \(leapMonthHits.count)")
        let leapParts = chinese.dateComponents([.month, .isLeapMonth, .day], from: leapMonthHits[0])
        precondition(leapParts.month == 2 && leapParts.isLeapMonth == true && leapParts.day == 1,
                     "monthly leap month 2 components mismatch: \(leapParts)")

        let monthlyRegular2 = Rule.monthly(
            calendar: chinese,
            months: [.init(2, isLeap: false)],
            daysOfTheMonth: [1]
        )
        let regularMonthHits = Array(monthlyRegular2.recurrences(of: chineseStart, in: chineseYear2023))
        precondition(regularMonthHits.count == 1, "monthly regular month 2: expected 1 hit, got \(regularMonthHits.count)")
        let regularParts = chinese.dateComponents([.month, .isLeapMonth, .day], from: regularMonthHits[0])
        precondition(regularParts.month == 2 && regularParts.isLeapMonth == false && regularParts.day == 1,
                     "monthly regular month 2 components mismatch: \(regularParts)")
        precondition(regularMonthHits[0] < leapMonthHits[0],
                     "regular month 2 must precede leap month 2")

        let yearlyLeap2 = Rule.yearly(
            calendar: chinese,
            months: [.init(2, isLeap: true)],
            daysOfTheMonth: [1]
        )
        let yearlyLeapHits = Array(yearlyLeap2.recurrences(of: chineseStart, in: chineseYear2023))
        precondition(yearlyLeapHits == leapMonthHits, "yearly leap month 2 mismatch")

        let yearlyRegular2 = Rule.yearly(
            calendar: chinese,
            months: [.init(2, isLeap: false)],
            daysOfTheMonth: [1]
        )
        let yearlyRegularHits = Array(yearlyRegular2.recurrences(of: chineseStart, in: chineseYear2023))
        precondition(yearlyRegularHits == regularMonthHits, "yearly regular month 2 mismatch")

        // Yearly rule with empty months anchored on regular month 2 must skip leap month 2 in the same year.
        let yearlyAnchoredRegular = Rule.yearly(
            calendar: chinese,
            end: .afterOccurrences(2)
        )
        let anchoredHits = Array(yearlyAnchoredRegular.recurrences(of: regularMonthHits[0]))
        precondition(anchoredHits.count == 2, "yearly anchored regular month 2: expected 2 hits")
        for hit in anchoredHits {
            let p = chinese.dateComponents([.month, .isLeapMonth, .day], from: hit)
            precondition(p.month == 2 && p.isLeapMonth == false && p.day == 1,
                         "yearly anchored regular month 2 hit leap month unexpectedly: \(p)")
        }
        precondition(anchoredHits[1].timeIntervalSince(anchoredHits[0]) > 350 * 86_400,
                     "yearly anchored regular month 2 should advance to next year, not leap month 2")

        // 6. Range clipping and Codable / Equatable / Hashable round-trip.
        let clippedRange = ymd(2024, 2, 1, 0)..<ymd(2024, 4, 1, 0)
        let clipped = Array(monthLast.recurrences(of: ymd(2024, 1, 31), in: clippedRange))
        expectDates(clipped, [(2024, 2, 29), (2024, 3, 31)], "range clipping")

        let sample = Rule.yearly(
            calendar: chinese,
            interval: 2,
            end: .afterOccurrences(5),
            matchingPolicy: .strict,
            repeatedTimePolicy: .last,
            months: [.init(2, isLeap: true)],
            daysOfTheYear: [1, -1],
            weekdays: [.nth(-1, .friday)]
        )
        let encoded = try! JSONEncoder().encode(sample)
        let decoded = try! JSONDecoder().decode(Rule.self, from: encoded)
        precondition(decoded == sample, "Codable round-trip equality failed")
        precondition(decoded.hashValue == sample.hashValue, "Codable round-trip hash failed")

        print("Recurrence17 passed")
    }
}
