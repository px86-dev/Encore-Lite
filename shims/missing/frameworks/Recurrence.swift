// Calendar.RecurrenceRule (iOS 18): dates that come again, as calendars write them down (RFC 5545). The first date counts as a
// recurrence only if it follows the rule.
import Foundation

private typealias Rule = Calendar.EncoreRecurrence::RecurrenceRule

extension Calendar {
    public struct RecurrenceRule: Sendable, Equatable, Hashable, Codable {
        public enum Frequency: Int, Sendable, Codable, Equatable, Hashable { case minutely = 1, hourly, daily, weekly, monthly, yearly }
        public struct End: Sendable, Equatable, Hashable, Codable, CustomStringConvertible {
            private enum Kind: Hashable, Codable { case never, date(Date), count(Int) }
            private let kind: Kind
            public static func afterOccurrences(_ count: Int) -> Self { Self(kind: .count(count)) }
            public static func afterDate(_ date: Date) -> Self { Self(kind: .date(date)) }
            public static var never: Self { Self(kind: .never) }
            public var occurrences: Int? { if case .count(let count) = kind { return count }; return nil }
            public var date: Date? { if case .date(let date) = kind { return date }; return nil }
            public var description: String {
                switch kind { case .never: return "Never"; case .date(let date): return "After \(date)"; case .count(let count): return "After \(count) occurrence(s)" }
            }
        }
        public enum Weekday: Sendable, Equatable, Hashable, Codable { case every(Locale.Weekday), nth(Int, Locale.Weekday) }
        public struct Month: Sendable, ExpressibleByIntegerLiteral, Equatable, Hashable, Codable {
            public var index: Int
            public var isLeap: Bool
            public init(_ index: Int, isLeap: Bool = false) { (self.index, self.isLeap) = (index, isLeap) }
            public init(integerLiteral value: Int) { self.init(value) }
        }
        public var calendar: Calendar
        public var matchingPolicy: Calendar.MatchingPolicy
        public var repeatedTimePolicy: Calendar.RepeatedTimePolicy
        public var frequency: Calendar.EncoreRecurrence::RecurrenceRule.Frequency
        public var interval: Int
        public var end: Calendar.EncoreRecurrence::RecurrenceRule.End
        public var seconds: [Int]
        public var minutes: [Int]
        public var hours: [Int]
        public var weekdays: [Calendar.EncoreRecurrence::RecurrenceRule.Weekday]
        public var daysOfTheMonth: [Int]
        public var daysOfTheYear: [Int]
        public var months: [Calendar.EncoreRecurrence::RecurrenceRule.Month]
        public var weeks: [Int]
        public var setPositions: [Int]

        public init(calendar: Calendar, frequency: Calendar.EncoreRecurrence::RecurrenceRule.Frequency, interval: Int = 1, end: Calendar.EncoreRecurrence::RecurrenceRule.End = .never,
                    matchingPolicy: Calendar.MatchingPolicy = .nextTimePreservingSmallerComponents, repeatedTimePolicy: Calendar.RepeatedTimePolicy = .first,
                    months: [Calendar.EncoreRecurrence::RecurrenceRule.Month] = [], daysOfTheYear: [Int] = [], daysOfTheMonth: [Int] = [], weeks: [Int] = [],
                    weekdays: [Calendar.EncoreRecurrence::RecurrenceRule.Weekday] = [], hours: [Int] = [], minutes: [Int] = [], seconds: [Int] = [], setPositions: [Int] = []) {
            (self.calendar, self.frequency, self.interval, self.end) = (calendar, frequency, interval, end)
            (self.matchingPolicy, self.repeatedTimePolicy) = (matchingPolicy, repeatedTimePolicy)
            (self.months, self.daysOfTheYear, self.daysOfTheMonth, self.weeks, self.weekdays) = (months, daysOfTheYear, daysOfTheMonth, weeks, weekdays)
            (self.hours, self.minutes, self.seconds, self.setPositions) = (hours, minutes, seconds, setPositions)
        }

        private var matching: Int { switch matchingPolicy { case .nextTime: return 0; case .nextTimePreservingSmallerComponents: return 1; case .previousTimePreservingSmallerComponents: return 2; default: return 3 } }
        private var repeated: Int { switch repeatedTimePolicy { case .first: return 0; default: return 1 } }
        public static func == (a: Self, b: Self) -> Bool {
            a.calendar == b.calendar && a.frequency == b.frequency && a.interval == b.interval && a.end == b.end && a.matching == b.matching && a.repeated == b.repeated && a.months == b.months
                && a.daysOfTheYear == b.daysOfTheYear && a.daysOfTheMonth == b.daysOfTheMonth && a.weeks == b.weeks && a.weekdays == b.weekdays && a.hours == b.hours && a.minutes == b.minutes
                && a.seconds == b.seconds && a.setPositions == b.setPositions
        }
        public func hash(into hasher: inout Hasher) {
            hasher.combine(calendar); hasher.combine(frequency); hasher.combine(interval); hasher.combine(end); hasher.combine(matching); hasher.combine(repeated); hasher.combine(months)
            hasher.combine(daysOfTheYear); hasher.combine(daysOfTheMonth); hasher.combine(weeks); hasher.combine(weekdays); hasher.combine([hours, minutes, seconds, setPositions])
        }
        private enum CodingKeys: String, CodingKey { case calendar, matchingPolicy, repeatedTimePolicy, frequency, interval, end, seconds, minutes, hours, weekdays, daysOfTheMonth, daysOfTheYear, months, weeks, setPositions }
        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let policies: [Calendar.MatchingPolicy] = [.nextTime, .nextTimePreservingSmallerComponents, .previousTimePreservingSmallerComponents, .strict], policy = try c.decode(Int.self, forKey: .matchingPolicy)
            self.init(calendar: try c.decode(Calendar.self, forKey: .calendar), frequency: try c.decode(Frequency.self, forKey: .frequency), interval: try c.decode(Int.self, forKey: .interval),
                      end: try c.decode(End.self, forKey: .end), matchingPolicy: policies.indices.contains(policy) ? policies[policy] : .nextTimePreservingSmallerComponents,
                      repeatedTimePolicy: try c.decode(Int.self, forKey: .repeatedTimePolicy) == 0 ? .first : .last, months: try c.decode([Month].self, forKey: .months),
                      daysOfTheYear: try c.decode([Int].self, forKey: .daysOfTheYear), daysOfTheMonth: try c.decode([Int].self, forKey: .daysOfTheMonth), weeks: try c.decode([Int].self, forKey: .weeks),
                      weekdays: try c.decode([Weekday].self, forKey: .weekdays), hours: try c.decode([Int].self, forKey: .hours), minutes: try c.decode([Int].self, forKey: .minutes),
                      seconds: try c.decode([Int].self, forKey: .seconds), setPositions: try c.decode([Int].self, forKey: .setPositions))
        }
        public func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(calendar, forKey: .calendar); try c.encode(matching, forKey: .matchingPolicy); try c.encode(repeated, forKey: .repeatedTimePolicy); try c.encode(frequency, forKey: .frequency)
            try c.encode(interval, forKey: .interval); try c.encode(end, forKey: .end); try c.encode(months, forKey: .months); try c.encode(weekdays, forKey: .weekdays)
            for (key, list) in [(CodingKeys.seconds, seconds), (.minutes, minutes), (.hours, hours), (.daysOfTheMonth, daysOfTheMonth), (.daysOfTheYear, daysOfTheYear), (.weeks, weeks), (.setPositions, setPositions)] { try c.encode(list, forKey: key) }
        }

        public func recurrences(of start: Date, in range: Range<Date>? = nil) -> some Sequence<Date> & Sendable { EncoreRecurrences(rule: self, start: start, range: range) }

        public static func minutely(calendar: Calendar, interval: Int = 1, end: Calendar.EncoreRecurrence::RecurrenceRule.End = .never, matchingPolicy: Calendar.MatchingPolicy = .nextTimePreservingSmallerComponents, repeatedTimePolicy: Calendar.RepeatedTimePolicy = .first, months: [Calendar.EncoreRecurrence::RecurrenceRule.Month] = [], daysOfTheYear: [Int] = [], daysOfTheMonth: [Int] = [], weekdays: [Calendar.EncoreRecurrence::RecurrenceRule.Weekday] = [], hours: [Int] = [], minutes: [Int] = [], seconds: [Int] = [], setPositions: [Int] = []) -> Calendar.EncoreRecurrence::RecurrenceRule {
            Calendar.EncoreRecurrence::RecurrenceRule(calendar: calendar, frequency: .minutely, interval: interval, end: end, matchingPolicy: matchingPolicy, repeatedTimePolicy: repeatedTimePolicy, months: months, daysOfTheYear: daysOfTheYear, daysOfTheMonth: daysOfTheMonth, weekdays: weekdays, hours: hours, minutes: minutes, seconds: seconds, setPositions: setPositions)
        }
        public static func hourly(calendar: Calendar, interval: Int = 1, end: Calendar.EncoreRecurrence::RecurrenceRule.End = .never, matchingPolicy: Calendar.MatchingPolicy = .nextTimePreservingSmallerComponents, repeatedTimePolicy: Calendar.RepeatedTimePolicy = .first, months: [Calendar.EncoreRecurrence::RecurrenceRule.Month] = [], daysOfTheYear: [Int] = [], daysOfTheMonth: [Int] = [], weekdays: [Calendar.EncoreRecurrence::RecurrenceRule.Weekday] = [], hours: [Int] = [], minutes: [Int] = [], seconds: [Int] = [], setPositions: [Int] = []) -> Calendar.EncoreRecurrence::RecurrenceRule {
            Calendar.EncoreRecurrence::RecurrenceRule(calendar: calendar, frequency: .hourly, interval: interval, end: end, matchingPolicy: matchingPolicy, repeatedTimePolicy: repeatedTimePolicy, months: months, daysOfTheYear: daysOfTheYear, daysOfTheMonth: daysOfTheMonth, weekdays: weekdays, hours: hours, minutes: minutes, seconds: seconds, setPositions: setPositions)
        }
        public static func daily(calendar: Calendar, interval: Int = 1, end: Calendar.EncoreRecurrence::RecurrenceRule.End = .never, matchingPolicy: Calendar.MatchingPolicy = .nextTimePreservingSmallerComponents, repeatedTimePolicy: Calendar.RepeatedTimePolicy = .first, months: [Calendar.EncoreRecurrence::RecurrenceRule.Month] = [], daysOfTheMonth: [Int] = [], weekdays: [Calendar.EncoreRecurrence::RecurrenceRule.Weekday] = [], hours: [Int] = [], minutes: [Int] = [], seconds: [Int] = [], setPositions: [Int] = []) -> Calendar.EncoreRecurrence::RecurrenceRule {
            Calendar.EncoreRecurrence::RecurrenceRule(calendar: calendar, frequency: .daily, interval: interval, end: end, matchingPolicy: matchingPolicy, repeatedTimePolicy: repeatedTimePolicy, months: months, daysOfTheMonth: daysOfTheMonth, weekdays: weekdays, hours: hours, minutes: minutes, seconds: seconds, setPositions: setPositions)
        }
        public static func weekly(calendar: Calendar, interval: Int = 1, end: Calendar.EncoreRecurrence::RecurrenceRule.End = .never, matchingPolicy: Calendar.MatchingPolicy = .nextTimePreservingSmallerComponents, repeatedTimePolicy: Calendar.RepeatedTimePolicy = .first, months: [Calendar.EncoreRecurrence::RecurrenceRule.Month] = [], weekdays: [Calendar.EncoreRecurrence::RecurrenceRule.Weekday] = [], hours: [Int] = [], minutes: [Int] = [], seconds: [Int] = [], setPositions: [Int] = []) -> Calendar.EncoreRecurrence::RecurrenceRule {
            Calendar.EncoreRecurrence::RecurrenceRule(calendar: calendar, frequency: .weekly, interval: interval, end: end, matchingPolicy: matchingPolicy, repeatedTimePolicy: repeatedTimePolicy, months: months, weekdays: weekdays, hours: hours, minutes: minutes, seconds: seconds, setPositions: setPositions)
        }
        public static func monthly(calendar: Calendar, interval: Int = 1, end: Calendar.EncoreRecurrence::RecurrenceRule.End = .never, matchingPolicy: Calendar.MatchingPolicy = .nextTimePreservingSmallerComponents, repeatedTimePolicy: Calendar.RepeatedTimePolicy = .first, months: [Calendar.EncoreRecurrence::RecurrenceRule.Month] = [], daysOfTheMonth: [Int] = [], weekdays: [Calendar.EncoreRecurrence::RecurrenceRule.Weekday] = [], hours: [Int] = [], minutes: [Int] = [], seconds: [Int] = [], setPositions: [Int] = []) -> Calendar.EncoreRecurrence::RecurrenceRule {
            Calendar.EncoreRecurrence::RecurrenceRule(calendar: calendar, frequency: .monthly, interval: interval, end: end, matchingPolicy: matchingPolicy, repeatedTimePolicy: repeatedTimePolicy, months: months, daysOfTheMonth: daysOfTheMonth, weekdays: weekdays, hours: hours, minutes: minutes, seconds: seconds, setPositions: setPositions)
        }
        public static func yearly(calendar: Calendar, interval: Int = 1, end: Calendar.EncoreRecurrence::RecurrenceRule.End = .never, matchingPolicy: Calendar.MatchingPolicy = .nextTimePreservingSmallerComponents, repeatedTimePolicy: Calendar.RepeatedTimePolicy = .first, months: [Calendar.EncoreRecurrence::RecurrenceRule.Month] = [], daysOfTheYear: [Int] = [], daysOfTheMonth: [Int] = [], weeks: [Int] = [], weekdays: [Calendar.EncoreRecurrence::RecurrenceRule.Weekday] = [], hours: [Int] = [], minutes: [Int] = [], seconds: [Int] = [], setPositions: [Int] = []) -> Calendar.EncoreRecurrence::RecurrenceRule {
            Calendar.EncoreRecurrence::RecurrenceRule(calendar: calendar, frequency: .yearly, interval: interval, end: end, matchingPolicy: matchingPolicy, repeatedTimePolicy: repeatedTimePolicy, months: months, daysOfTheYear: daysOfTheYear, daysOfTheMonth: daysOfTheMonth, weeks: weeks, weekdays: weekdays, hours: hours, minutes: minutes, seconds: seconds, setPositions: setPositions)
        }
    }
}

struct EncoreRecurrences: Sequence, Sendable {
    let rule: Calendar.EncoreRecurrence::RecurrenceRule, start: Date, range: Range<Date>?
    func makeIterator() -> Iterator { Iterator(self) }

    struct Iterator: IteratorProtocol {
        private let rule: Calendar.EncoreRecurrence::RecurrenceRule, start: Date, range: Range<Date>?, calendar: Calendar
        private let anchor: DateComponents, first: Date
        private var turn = 0, found = 0, empty = 0, ready: [Date] = [], isDone = false

        init(_ all: EncoreRecurrences) {
            (rule, range, calendar) = (all.rule, all.range, all.rule.calendar)
            // Whole seconds, as the fields of a date are.
            start = Date(timeIntervalSinceReferenceDate: all.start.timeIntervalSinceReferenceDate.rounded(.down))
            if #available(iOS 17, macOS 14, *) {
                anchor = calendar.dateComponents([.era, .year, .month, .isLeapMonth, .day, .hour, .minute, .second, .weekday], from: start)
            } else {
                anchor = calendar.dateComponents([.era, .year, .month, .day, .hour, .minute, .second, .weekday], from: start)
            }
            first = calendar.dateInterval(of: rule.period, for: start)?.start ?? start
            isDone = rule.interval < 1
        }

        mutating func next() -> Date? {
            while !isDone {
                while let date = ready.first {
                    ready.removeFirst()
                    if let last = rule.end.date, date > last { isDone = true; return nil }
                    // Only what is in the range counts.
                    if let range { if date >= range.upperBound { isDone = true; return nil }; if date < range.lowerBound { continue } }
                    if let count = rule.end.occurrences, found >= count { isDone = true; return nil }
                    found += 1
                    return date
                }
                guard let base = calendar.date(byAdding: rule.period, value: turn * rule.interval, to: first) else { isDone = true; return nil }
                if let range, base < range.lowerBound, let next = calendar.date(byAdding: rule.period, value: (turn + 1) * rule.interval, to: first), next < range.lowerBound { turn += 1; continue }
                if let range, base >= range.upperBound { isDone = true; return nil }
                if let last = rule.end.date, base > last { isDone = true; return nil }
                turn += 1
                ready = dates(in: base).filter { $0 >= start }
                empty = ready.isEmpty ? empty + 1 : 0
                // A day that never comes, such as February 30.
                if empty > (rule.frequency == .minutely ? 600_000 : rule.frequency == .hourly ? 50_000 : 2000) { isDone = true }
            }
            return nil
        }

        // MARK: The dates of one minute, hour, day, week, month or year

        private func dates(in base: Date) -> [Date] {
            var days: [Date]
            switch rule.frequency {
            case .minutely, .hourly, .daily:
                let day = calendar.startOfDay(for: base)
                guard isWanted(day, months: true, yearDays: true, monthDays: true, weeks: true, weekdays: true) else { return [] }
                days = [day]
            case .weekly:
                let wanted = rule.weekdays.compactMap { day -> Int? in if case .every(let day) = day { return day.encoreNumber }; return nil }
                days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: base) }.filter { (wanted.isEmpty ? [anchor.weekday ?? 1] : wanted).contains(calendar.component(.weekday, from: $0)) }
                days = days.filter { isWanted($0, months: true, yearDays: false, monthDays: false, weeks: false, weekdays: false) }
            case .monthly:
                guard isWanted(base, months: true, yearDays: false, monthDays: false, weeks: false, weekdays: false) else { return [] }
                days = daysOfMonth(base)
            case .yearly: days = daysOfYear(base)
            }
            var all: [Date] = []
            for day in Set(days).sorted() {
                let hours = rule.frequency.rawValue >= 3 ? (rule.hours.isEmpty ? [anchor.hour ?? 0] : rule.hours) : [calendar.component(.hour, from: base)].filter { rule.hours.isEmpty || rule.hours.contains($0) }
                for hour in hours {
                    let minutes = rule.frequency.rawValue >= 2 ? (rule.minutes.isEmpty ? [anchor.minute ?? 0] : rule.minutes) : [calendar.component(.minute, from: base)].filter { rule.minutes.isEmpty || rule.minutes.contains($0) }
                    for minute in minutes {
                        for second in rule.seconds.isEmpty ? [anchor.second ?? 0] : rule.seconds {
                            if let date = time(day, hour, minute, second) { all.append(date) }
                        }
                    }
                }
            }
            all = Set(all).sorted()
            guard !rule.setPositions.isEmpty else { return all }
            return Set(rule.setPositions.compactMap { p -> Date? in
                let i = p > 0 ? p - 1 : all.count + p
                return p != 0 && all.indices.contains(i) ? all[i] : nil
            }).sorted()
        }
        private func time(_ day: Date, _ hour: Int, _ minute: Int, _ second: Int) -> Date? {
            guard let date = calendar.date(bySettingHour: hour, minute: minute, second: Swift.min(second, 59), of: day, matchingPolicy: rule.matchingPolicy, repeatedTimePolicy: rule.repeatedTimePolicy) else { return nil }
            // An hour that a change of the clocks leaves out can end up on the next day.
            return calendar.isDate(date, inSameDayAs: day) ? date : nil
        }
        private func monthParts(_ day: Date) -> DateComponents {
            if #available(iOS 17, macOS 14, *) {
                return calendar.dateComponents([.month, .isLeapMonth], from: day)
            }
            return calendar.dateComponents([.month], from: day)
        }
        private func isMonth(_ day: Date) -> Bool {
            guard !rule.months.isEmpty else { return true }
            let parts = monthParts(day)
            return rule.months.contains { $0.index == parts.month && $0.isLeap == (parts.isLeapMonth ?? false) }
        }
        private func isAnchorMonth(_ day: Date) -> Bool {
            let parts = monthParts(day)
            return parts.month == anchor.month && (parts.isLeapMonth ?? false) == (anchor.isLeapMonth ?? false)
        }
        private func daysCount(in larger: Calendar.Component, for day: Date) -> Int? {
            guard let span = calendar.dateInterval(of: larger, for: day) else { return nil }
            return calendar.dateComponents([.day], from: span.start, to: span.end).day
        }
        private func isWanted(_ day: Date, months: Bool, yearDays: Bool, monthDays: Bool, weeks: Bool, weekdays: Bool) -> Bool {
            if months, !isMonth(day) { return false }
            func holds(_ list: [Int], _ unit: Calendar.Component, in larger: Calendar.Component) -> Bool {
                guard !list.isEmpty else { return true }
                guard let place = calendar.ordinality(of: unit, in: larger, for: day) else { return false }
                let size = unit == .day ? daysCount(in: larger, for: day) : calendar.range(of: unit, in: larger, for: day)?.count
                guard let size, size > 0 else { return false }
                return list.contains(place) || list.contains(place - size - 1)
            }
            if yearDays, !holds(rule.daysOfTheYear, .day, in: .year) { return false }
            if monthDays, !holds(rule.daysOfTheMonth, .day, in: .month) { return false }
            if weekdays, !rule.weekdays.isEmpty {
                let number = calendar.component(.weekday, from: day)
                guard rule.weekdays.contains(where: { if case .every(let day) = $0 { return day.encoreNumber == number }; return false }) else { return false }
            }
            return true
        }
        private func all(of unit: Calendar.Component, _ base: Date) -> [Date] {
            guard let span = calendar.dateInterval(of: unit, for: base), let count = calendar.dateComponents([.day], from: span.start, to: span.end).day else { return [] }
            return (0..<Swift.max(0, count)).compactMap { calendar.date(byAdding: .day, value: $0, to: span.start) }
        }
        private func pick(_ days: [Date], _ places: [Int]) -> [Date] {
            places.compactMap { p in
                let i = p > 0 ? p - 1 : days.count + p
                return p != 0 && days.indices.contains(i) ? days[i] : nil
            }
        }
        /// In a month or year a day of the week stands for the first of its kind, unless its number is given.
        private func weekdays(among days: [Date], all: Bool = false) -> [Date] {
            rule.weekdays.flatMap { wanted -> [Date] in
                switch wanted {
                case .every(let day): return Array(days.filter { calendar.component(.weekday, from: $0) == day.encoreNumber }.prefix(all ? days.count : 1))
                case .nth(let n, let day): return pick(days.filter { calendar.component(.weekday, from: $0) == day.encoreNumber }, [n])
                }
            }
        }
        /// The day of the first date; in a month without it, what the policy for missing times says.
        private func anchorDay(_ days: [Date]) -> [Date] {
            let day = anchor.day ?? 1
            guard day > days.count, let last = days.last else { return pick(days, [day]) }
            switch rule.matchingPolicy {
            case .strict: return []
            case .previousTimePreservingSmallerComponents: return [last]
            default: return calendar.date(byAdding: .day, value: 1, to: last).map { [$0] } ?? []
            }
        }
        private func daysOfMonth(_ base: Date) -> [Date] {
            let days = all(of: .month, base)
            if rule.daysOfTheMonth.isEmpty, rule.weekdays.isEmpty { return anchorDay(days) }
            if rule.weekdays.isEmpty { return pick(days, rule.daysOfTheMonth) }
            let named = weekdays(among: days, all: !rule.daysOfTheMonth.isEmpty)
            return rule.daysOfTheMonth.isEmpty ? named : named.filter(Set(pick(days, rule.daysOfTheMonth)).contains)
        }
        private func daysOfYear(_ base: Date) -> [Date] {
            let year = all(of: .year, base)
            if !rule.weeks.isEmpty {
                // Weeks belong to the year most of their days are in.
                var starts: [Date] = []
                for day in year where calendar.dateInterval(of: .weekOfYear, for: day)?.start == day || day == year.first {
                    if let start = calendar.dateInterval(of: .weekOfYear, for: day)?.start, calendar.component(.yearForWeekOfYear, from: day) == calendar.component(.year, from: year[year.count / 2]), !starts.contains(start) { starts.append(start) }
                }
                let days = pick(starts, rule.weeks).flatMap { start in (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) } }.filter(isMonth)
                return rule.weekdays.isEmpty ? days.filter { calendar.component(.weekday, from: $0) == anchor.weekday } : weekdays(among: days)
            }
            if !rule.daysOfTheYear.isEmpty {
                let days = pick(year, rule.daysOfTheYear).filter(isMonth)
                return rule.weekdays.isEmpty && rule.daysOfTheMonth.isEmpty ? days : days.filter { isWanted($0, months: false, yearDays: false, monthDays: true, weeks: false, weekdays: true) }
            }
            if rule.months.isEmpty, rule.daysOfTheMonth.isEmpty, !rule.weekdays.isEmpty {
                return weekdays(among: year)
            }
            var months: [Date] = []
            for day in year where calendar.component(.day, from: day) == 1 && (rule.months.isEmpty ? isAnchorMonth(day) : isMonth(day)) { months.append(day) }
            return months.flatMap(daysOfMonth)
        }
    }
}
private extension Calendar.EncoreRecurrence::RecurrenceRule {
    var period: Calendar.Component { switch frequency { case .minutely: return .minute; case .hourly: return .hour; case .daily: return .day; case .weekly: return .weekOfYear; case .monthly: return .month; case .yearly: return .year } }
}
private extension Locale.Weekday {
    var encoreNumber: Int { switch self { case .sunday: return 1; case .monday: return 2; case .tuesday: return 3; case .wednesday: return 4; case .thursday: return 5; case .friday: return 6; case .saturday: return 7; @unknown default: return 1 } }
}
