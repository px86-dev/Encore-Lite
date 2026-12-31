// Foundation seam: iOS 15's date format styles, built on iOS 13's DateFormatter.
import Foundation

public protocol FormatStyle<FormatInput, FormatOutput>: Codable, Hashable {
    associatedtype FormatInput
    associatedtype FormatOutput

    func format(_ value: FormatInput) -> FormatOutput
    func locale(_ locale: Locale) -> Self
}

public extension FormatStyle {
    func locale(_ locale: Locale) -> Self { self }
}

public typealias _EncoreFormatStyle = FormatStyle

public struct FormatStyleCapitalizationContext: Codable, Hashable, Sendable {
    fileprivate enum Value: String, Codable, Hashable, Sendable {
        case unknown, standalone, listItem, beginningOfSentence, middleOfSentence
    }

    fileprivate let value: Value

    fileprivate init(_ value: Value) {
        self.value = value
    }

    public static var unknown: FormatStyleCapitalizationContext { .init(.unknown) }
    public static var standalone: FormatStyleCapitalizationContext { .init(.standalone) }
    public static var listItem: FormatStyleCapitalizationContext { .init(.listItem) }
    public static var beginningOfSentence: FormatStyleCapitalizationContext { .init(.beginningOfSentence) }
    public static var middleOfSentence: FormatStyleCapitalizationContext { .init(.middleOfSentence) }

    public static func == (a: FormatStyleCapitalizationContext, b: FormatStyleCapitalizationContext) -> Bool {
        a.value == b.value
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(value)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.value = try container.decode(Value.self)
    }

    var formattingContext: Formatter.Context {
        switch value {
        case .unknown: return .unknown
        case .standalone: return .standalone
        case .listItem: return .listItem
        case .beginningOfSentence: return .beginningOfSentence
        case .middleOfSentence: return .middleOfSentence
        }
    }
}

extension Date {
    public struct FormatStyle: Codable, Hashable, Sendable {
        public struct DateStyle: Codable, Hashable, Sendable {
            fileprivate enum Value: String, Codable, Hashable, Sendable {
                case omitted, numeric, abbreviated, long, complete
            }

            fileprivate let value: Value

            fileprivate init(_ value: Value) {
                self.value = value
            }

            public static let omitted: DateStyle = .init(.omitted)
            public static let numeric: DateStyle = .init(.numeric)
            public static let abbreviated: DateStyle = .init(.abbreviated)
            public static let long: DateStyle = .init(.long)
            public static let complete: DateStyle = .init(.complete)

            public static func == (a: DateStyle, b: DateStyle) -> Bool {
                a.value == b.value
            }

            public func hash(into hasher: inout Hasher) {
                hasher.combine(value)
            }

            public func encode(to encoder: Encoder) throws {
                var container = encoder.singleValueContainer()
                try container.encode(value)
            }

            public init(from decoder: Decoder) throws {
                let container = try decoder.singleValueContainer()
                self.value = try container.decode(Value.self)
            }

            fileprivate var formatterStyle: DateFormatter.Style {
                switch value {
                case .omitted: return .none
                case .numeric: return .short
                case .abbreviated: return .medium
                case .long: return .long
                case .complete: return .full
                }
            }
        }

        public struct TimeStyle: Codable, Hashable, Sendable {
            fileprivate enum Value: String, Codable, Hashable, Sendable {
                case omitted, shortened, standard, complete
            }

            fileprivate let value: Value

            fileprivate init(_ value: Value) {
                self.value = value
            }

            public static let omitted: TimeStyle = .init(.omitted)
            public static let shortened: TimeStyle = .init(.shortened)
            public static let standard: TimeStyle = .init(.standard)
            public static let complete: TimeStyle = .init(.complete)

            public static func == (a: TimeStyle, b: TimeStyle) -> Bool {
                a.value == b.value
            }

            public func hash(into hasher: inout Hasher) {
                hasher.combine(value)
            }

            public func encode(to encoder: Encoder) throws {
                var container = encoder.singleValueContainer()
                try container.encode(value)
            }

            public init(from decoder: Decoder) throws {
                let container = try decoder.singleValueContainer()
                self.value = try container.decode(Value.self)
            }

            fileprivate var formatterStyle: DateFormatter.Style {
                switch value {
                case .omitted: return .none
                case .shortened: return .short
                case .standard: return .medium
                case .complete: return .long
                }
            }
        }

        public struct Symbol: Hashable, Sendable {
            public struct Era: Hashable, Sendable {
                fileprivate let pattern: String

                public static var abbreviated: Era { .init(pattern: "G") }
                public static var wide: Era { .init(pattern: "GGGG") }
                public static var narrow: Era { .init(pattern: "GGGGG") }
            }

            public struct Year: Hashable, Sendable {
                fileprivate let pattern: String

                public static var defaultDigits: Year { .init(pattern: "y") }
                public static var twoDigits: Year { .init(pattern: "yy") }

                public static func padded(_ length: Int) -> Year {
                    .init(pattern: String(repeating: "y", count: max(1, length)))
                }

                public static func relatedGregorian(minimumLength: Int = 1) -> Year {
                    .init(pattern: String(repeating: "r", count: max(1, minimumLength)))
                }

                public static func extended(minimumLength: Int = 1) -> Year {
                    .init(pattern: String(repeating: "u", count: max(1, minimumLength)))
                }
            }

            public struct YearForWeekOfYear: Hashable, Sendable {
                fileprivate let pattern: String

                public static var defaultDigits: YearForWeekOfYear { .init(pattern: "Y") }
                public static var twoDigits: YearForWeekOfYear { .init(pattern: "YY") }

                public static func padded(_ length: Int) -> YearForWeekOfYear {
                    .init(pattern: String(repeating: "Y", count: max(1, length)))
                }
            }

            public struct CyclicYear: Hashable, Sendable {
                fileprivate let pattern: String

                public static var abbreviated: CyclicYear { .init(pattern: "U") }
                public static var wide: CyclicYear { .init(pattern: "UUUU") }
                public static var narrow: CyclicYear { .init(pattern: "UUUUU") }
            }

            public struct Quarter: Hashable, Sendable {
                fileprivate let pattern: String

                public static var oneDigit: Quarter { .init(pattern: "Q") }
                public static var twoDigits: Quarter { .init(pattern: "QQ") }
                public static var abbreviated: Quarter { .init(pattern: "QQQ") }
                public static var wide: Quarter { .init(pattern: "QQQQ") }
                public static var narrow: Quarter { .init(pattern: "QQQQQ") }
            }

            public struct StandaloneQuarter: Hashable, Sendable {
                fileprivate let pattern: String

                public static var oneDigit: StandaloneQuarter { .init(pattern: "q") }
                public static var twoDigits: StandaloneQuarter { .init(pattern: "qq") }
                public static var abbreviated: StandaloneQuarter { .init(pattern: "qqq") }
                public static var wide: StandaloneQuarter { .init(pattern: "qqqq") }
                public static var narrow: StandaloneQuarter { .init(pattern: "qqqqq") }
            }

            public struct Month: Hashable, Sendable {
                fileprivate let pattern: String

                public static var defaultDigits: Month { .init(pattern: "M") }
                public static var twoDigits: Month { .init(pattern: "MM") }
                public static var abbreviated: Month { .init(pattern: "MMM") }
                public static var wide: Month { .init(pattern: "MMMM") }
                public static var narrow: Month { .init(pattern: "MMMMM") }
            }

            public struct StandaloneMonth: Hashable, Sendable {
                fileprivate let pattern: String

                public static var defaultDigits: StandaloneMonth { .init(pattern: "L") }
                public static var twoDigits: StandaloneMonth { .init(pattern: "LL") }
                public static var abbreviated: StandaloneMonth { .init(pattern: "LLL") }
                public static var wide: StandaloneMonth { .init(pattern: "LLLL") }
                public static var narrow: StandaloneMonth { .init(pattern: "LLLLL") }
            }

            public struct Week: Hashable, Sendable {
                fileprivate let pattern: String

                public static var defaultDigits: Week { .init(pattern: "w") }
                public static var twoDigits: Week { .init(pattern: "ww") }
                public static var weekOfMonth: Week { .init(pattern: "W") }
            }

            public struct Day: Hashable, Sendable {
                fileprivate let pattern: String

                public static var defaultDigits: Day { .init(pattern: "d") }
                public static var twoDigits: Day { .init(pattern: "dd") }
                public static var ordinalOfDayInMonth: Day { .init(pattern: "do") }

                public static func julianModified(minimumLength: Int = 1) -> Day {
                    .init(pattern: String(repeating: "g", count: max(1, minimumLength)))
                }
            }

            public struct DayOfYear: Hashable, Sendable {
                fileprivate let pattern: String

                public static var defaultDigits: DayOfYear { .init(pattern: "D") }
                public static var twoDigits: DayOfYear { .init(pattern: "DD") }
                public static var threeDigits: DayOfYear { .init(pattern: "DDD") }
            }

            public struct Weekday: Hashable, Sendable {
                fileprivate let pattern: String

                public static var abbreviated: Weekday { .init(pattern: "EEE") }
                public static var wide: Weekday { .init(pattern: "EEEE") }
                public static var narrow: Weekday { .init(pattern: "EEEEE") }
                public static var short: Weekday { .init(pattern: "EEEEEE") }
                public static var oneDigit: Weekday { .init(pattern: "e") }
                public static var twoDigits: Weekday { .init(pattern: "ee") }
            }

            public struct StandaloneWeekday: Hashable, Sendable {
                fileprivate let pattern: String

                public static var oneDigit: StandaloneWeekday { .init(pattern: "c") }
                public static var abbreviated: StandaloneWeekday { .init(pattern: "ccc") }
                public static var wide: StandaloneWeekday { .init(pattern: "cccc") }
                public static var narrow: StandaloneWeekday { .init(pattern: "ccccc") }
                public static var short: StandaloneWeekday { .init(pattern: "cccccc") }
            }

            public struct DayPeriod: Hashable, Sendable {
                public enum Width: Hashable, Sendable {
                    case abbreviated, wide, narrow

                    fileprivate var letters: Int {
                        switch self {
                        case .abbreviated: return 1
                        case .wide: return 4
                        case .narrow: return 5
                        }
                    }
                }

                fileprivate let pattern: String

                public static func standard(_ width: Width) -> DayPeriod {
                    .init(pattern: String(repeating: "a", count: width.letters))
                }

                public static func with12s(_ width: Width) -> DayPeriod {
                    .init(pattern: String(repeating: "b", count: width.letters))
                }

                public static func conversational(_ width: Width) -> DayPeriod {
                    .init(pattern: String(repeating: "B", count: width.letters))
                }
            }

            public struct Hour: Hashable, Sendable {
                public struct AMPMStyle: Codable, Hashable, Sendable {
                    fileprivate enum Value: String, Codable, Hashable, Sendable {
                        case omitted, narrow, abbreviated, wide
                    }

                    fileprivate let value: Value

                    fileprivate init(_ value: Value) {
                        self.value = value
                    }

                    public static let omitted: AMPMStyle = .init(.omitted)
                    public static let narrow: AMPMStyle = .init(.narrow)
                    public static let abbreviated: AMPMStyle = .init(.abbreviated)
                    public static let wide: AMPMStyle = .init(.wide)

                    public static func == (a: AMPMStyle, b: AMPMStyle) -> Bool {
                        a.value == b.value
                    }

                    public func hash(into hasher: inout Hasher) {
                        hasher.combine(value)
                    }

                    public func encode(to encoder: Encoder) throws {
                        var container = encoder.singleValueContainer()
                        try container.encode(value)
                    }

                    public init(from decoder: Decoder) throws {
                        let container = try decoder.singleValueContainer()
                        self.value = try container.decode(Value.self)
                    }
                }

                fileprivate let twoDigits: Bool
                fileprivate let conversational: Bool
                fileprivate let amPM: AMPMStyle

                public static func defaultDigits(amPM: AMPMStyle) -> Hour {
                    .init(twoDigits: false, conversational: false, amPM: amPM)
                }

                public static func twoDigits(amPM: AMPMStyle) -> Hour {
                    .init(twoDigits: true, conversational: false, amPM: amPM)
                }

                public static func conversationalDefaultDigits(amPM: AMPMStyle) -> Hour {
                    .init(twoDigits: false, conversational: true, amPM: amPM)
                }

                public static func conversationalTwoDigits(amPM: AMPMStyle) -> Hour {
                    .init(twoDigits: true, conversational: true, amPM: amPM)
                }

                @available(*, deprecated, renamed: "defaultDigits(amPM:)")
                public static var defaultDigitsNoAMPM: Hour {
                    .defaultDigits(amPM: .omitted)
                }

                @available(*, deprecated, renamed: "twoDigits(amPM:)")
                public static var twoDigitsNoAMPM: Hour {
                    .twoDigits(amPM: .omitted)
                }
            }

            public struct VerbatimHour: Hashable, Sendable {
                public struct HourCycle: Codable, Hashable, Sendable {
                    fileprivate enum Value: String, Codable, Hashable, Sendable {
                        case zeroBased, oneBased
                    }

                    fileprivate let value: Value

                    fileprivate init(_ value: Value) {
                        self.value = value
                    }

                    public static let zeroBased: HourCycle = .init(.zeroBased)
                    public static let oneBased: HourCycle = .init(.oneBased)

                    public static func == (a: HourCycle, b: HourCycle) -> Bool {
                        a.value == b.value
                    }

                    public func hash(into hasher: inout Hasher) {
                        hasher.combine(value)
                    }

                    public func encode(to encoder: Encoder) throws {
                        var container = encoder.singleValueContainer()
                        try container.encode(value)
                    }

                    public init(from decoder: Decoder) throws {
                        let container = try decoder.singleValueContainer()
                        self.value = try container.decode(Value.self)
                    }
                }

                public struct Clock: Codable, Hashable, Sendable {
                    fileprivate enum Value: String, Codable, Hashable, Sendable {
                        case twelveHour, twentyFourHour
                    }

                    fileprivate let value: Value

                    fileprivate init(_ value: Value) {
                        self.value = value
                    }

                    public static let twelveHour: Clock = .init(.twelveHour)
                    public static let twentyFourHour: Clock = .init(.twentyFourHour)

                    public static func == (a: Clock, b: Clock) -> Bool {
                        a.value == b.value
                    }

                    public func hash(into hasher: inout Hasher) {
                        hasher.combine(value)
                    }

                    public func encode(to encoder: Encoder) throws {
                        var container = encoder.singleValueContainer()
                        try container.encode(value)
                    }

                    public init(from decoder: Decoder) throws {
                        let container = try decoder.singleValueContainer()
                        self.value = try container.decode(Value.self)
                    }
                }

                fileprivate let pattern: String

                fileprivate static func letter(clock: Clock, hourCycle: HourCycle) -> String {
                    switch (clock.value, hourCycle.value) {
                    case (.twelveHour, .zeroBased): return "K"
                    case (.twelveHour, .oneBased): return "h"
                    case (.twentyFourHour, .zeroBased): return "H"
                    case (.twentyFourHour, .oneBased): return "k"
                    }
                }

                public static func defaultDigits(clock: Clock, hourCycle: HourCycle) -> VerbatimHour {
                    .init(pattern: String(repeating: letter(clock: clock, hourCycle: hourCycle), count: 1))
                }

                public static func twoDigits(clock: Clock, hourCycle: HourCycle) -> VerbatimHour {
                    .init(pattern: String(repeating: letter(clock: clock, hourCycle: hourCycle), count: 2))
                }
            }

            public struct Minute: Hashable, Sendable {
                fileprivate let pattern: String

                public static var defaultDigits: Minute { .init(pattern: "m") }
                public static var twoDigits: Minute { .init(pattern: "mm") }
            }

            public struct Second: Hashable, Sendable {
                fileprivate let pattern: String

                public static var defaultDigits: Second { .init(pattern: "s") }
                public static var twoDigits: Second { .init(pattern: "ss") }
            }

            public struct SecondFraction: Hashable, Sendable {
                fileprivate let pattern: String
                fileprivate let kind: Int
                fileprivate let digits: Int

                public static func fractional(_ val: Int) -> SecondFraction {
                    .init(pattern: String(repeating: "S", count: max(0, min(9, val))), kind: 0, digits: val)
                }

                public static func milliseconds(_ val: Int) -> SecondFraction {
                    .init(pattern: String(repeating: "S", count: max(0, min(9, val))), kind: 1, digits: val)
                }
            }

            public struct TimeZone: Hashable, Sendable {
                public enum Width: Hashable, Sendable {
                    case short, long
                }

                fileprivate let pattern: String

                public static func specificName(_ width: Width) -> TimeZone {
                    .init(pattern: width == .short ? "z" : "zzzz")
                }

                public static func genericName(_ width: Width) -> TimeZone {
                    .init(pattern: width == .short ? "v" : "vvvv")
                }

                public static func iso8601(_ width: Width) -> TimeZone {
                    .init(pattern: width == .short ? "Z" : "ZZZZZ")
                }

                public static func localizedGMT(_ width: Width) -> TimeZone {
                    .init(pattern: width == .short ? "O" : "OOOO")
                }

                public static func identifier(_ width: Width) -> TimeZone {
                    .init(pattern: width == .short ? "V" : "VV")
                }

                public static var exemplarLocation: TimeZone { .init(pattern: "VVV") }
                public static var genericLocation: TimeZone { .init(pattern: "VVVV") }
            }
        }

        public var locale: Locale
        public var timeZone: TimeZone
        public var calendar: Calendar
        public var capitalizationContext: FormatStyleCapitalizationContext

        private var _dateStyle: DateStyle?
        private var _timeStyle: TimeStyle?
        private var _fields: [Field]

        private struct Field: Codable, Hashable, Sendable {
            var pattern: String
            var hourDigits: Int?
            var hourConversational: Bool
            var hourAMPM: Int?

            init(pattern: String = "", hourDigits: Int? = nil, hourConversational: Bool = false, hourAMPM: Int? = nil) {
                self.pattern = pattern
                self.hourDigits = hourDigits
                self.hourConversational = hourConversational
                self.hourAMPM = hourAMPM
            }
        }

        private enum CodingKeys: String, CodingKey {
            case locale, timeZone, calendar, capitalizationContext, dateStyle, timeStyle, fields
        }

        public init(
            date: Date.Encore13::FormatStyle.DateStyle? = nil,
            time: Date.Encore13::FormatStyle.TimeStyle? = nil,
            locale: Locale = .autoupdatingCurrent,
            calendar: Calendar = .autoupdatingCurrent,
            timeZone: TimeZone = .autoupdatingCurrent,
            capitalizationContext: FormatStyleCapitalizationContext = .unknown
        ) {
            self.locale = locale
            self.timeZone = timeZone
            self.calendar = calendar
            self.capitalizationContext = capitalizationContext
            self._dateStyle = date
            self._timeStyle = time
            self._fields = []
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.locale = try container.decode(Locale.self, forKey: .locale)
            self.timeZone = try container.decode(TimeZone.self, forKey: .timeZone)
            self.calendar = try container.decode(Calendar.self, forKey: .calendar)
            self.capitalizationContext = try container.decodeIfPresent(FormatStyleCapitalizationContext.self, forKey: .capitalizationContext) ?? .unknown
            self._dateStyle = try container.decodeIfPresent(DateStyle.self, forKey: .dateStyle)
            self._timeStyle = try container.decodeIfPresent(TimeStyle.self, forKey: .timeStyle)
            self._fields = try container.decodeIfPresent([Field].self, forKey: .fields) ?? []
        }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(locale, forKey: .locale)
            try container.encode(timeZone, forKey: .timeZone)
            try container.encode(calendar, forKey: .calendar)
            try container.encode(capitalizationContext, forKey: .capitalizationContext)
            try container.encodeIfPresent(_dateStyle, forKey: .dateStyle)
            try container.encodeIfPresent(_timeStyle, forKey: .timeStyle)
            try container.encode(_fields, forKey: .fields)
        }

        public var attributed: Date.Encore13::AttributedStyle {
            Date.Encore13::AttributedStyle(format: self)
        }

        private func adding(_ field: Field) -> Date.Encore13::FormatStyle {
            var copy = self
            copy._fields.append(field)
            return copy
        }

        public func era(_ format: Date.Encore13::FormatStyle.Symbol.Era = .abbreviated) -> Date.Encore13::FormatStyle {
            adding(Field(pattern: format.pattern))
        }

        public func year(_ format: Date.Encore13::FormatStyle.Symbol.Year = .defaultDigits) -> Date.Encore13::FormatStyle {
            adding(Field(pattern: format.pattern))
        }

        public func quarter(_ format: Date.Encore13::FormatStyle.Symbol.Quarter = .abbreviated) -> Date.Encore13::FormatStyle {
            adding(Field(pattern: format.pattern))
        }

        public func month(_ format: Date.Encore13::FormatStyle.Symbol.Month = .abbreviated) -> Date.Encore13::FormatStyle {
            adding(Field(pattern: format.pattern))
        }

        public func week(_ format: Date.Encore13::FormatStyle.Symbol.Week = .defaultDigits) -> Date.Encore13::FormatStyle {
            adding(Field(pattern: format.pattern))
        }

        public func day(_ format: Date.Encore13::FormatStyle.Symbol.Day = .defaultDigits) -> Date.Encore13::FormatStyle {
            adding(Field(pattern: format.pattern))
        }

        public func dayOfYear(_ format: Date.Encore13::FormatStyle.Symbol.DayOfYear = .defaultDigits) -> Date.Encore13::FormatStyle {
            adding(Field(pattern: format.pattern))
        }

        public func weekday(_ format: Date.Encore13::FormatStyle.Symbol.Weekday = .abbreviated) -> Date.Encore13::FormatStyle {
            adding(Field(pattern: format.pattern))
        }

        public func hour(_ format: Date.Encore13::FormatStyle.Symbol.Hour = .defaultDigits(amPM: .abbreviated)) -> Date.Encore13::FormatStyle {
            let ampm: Int
            switch format.amPM.value {
            case .omitted: ampm = 0
            case .narrow: ampm = 1
            case .abbreviated: ampm = 2
            case .wide: ampm = 3
            }
            return adding(Field(
                hourDigits: format.twoDigits ? 2 : 1,
                hourConversational: format.conversational,
                hourAMPM: ampm
            ))
        }

        public func minute(_ format: Date.Encore13::FormatStyle.Symbol.Minute = .defaultDigits) -> Date.Encore13::FormatStyle {
            adding(Field(pattern: format.pattern))
        }

        public func second(_ format: Date.Encore13::FormatStyle.Symbol.Second = .defaultDigits) -> Date.Encore13::FormatStyle {
            adding(Field(pattern: format.pattern))
        }

        public func secondFraction(_ format: Date.Encore13::FormatStyle.Symbol.SecondFraction) -> Date.Encore13::FormatStyle {
            adding(Field(pattern: format.pattern))
        }

        public func timeZone(_ format: Date.Encore13::FormatStyle.Symbol.TimeZone = .specificName(.short)) -> Date.Encore13::FormatStyle {
            adding(Field(pattern: format.pattern))
        }

        public func locale(_ locale: Locale) -> Date.Encore13::FormatStyle {
            var copy = self
            copy.locale = locale
            return copy
        }

        private static func dayPeriodCount(_ ampm: Int) -> Int? {
            switch ampm {
            case 1: return 5
            case 2: return 1
            case 3: return 4
            default: return nil
            }
        }

        private func skeleton(for field: Field) -> String {
            guard let digits = field.hourDigits, let ampm = field.hourAMPM else {
                return field.pattern
            }
            let preferred = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale) ?? "h a"
            let uses24Hour = preferred.rangeOfCharacter(from: CharacterSet(charactersIn: "Hk")) != nil
            let hourLetter: String
            if uses24Hour {
                hourLetter = preferred.range(of: "k") != nil ? "k" : "H"
            } else {
                hourLetter = "h"
            }
            var result = String(repeating: hourLetter, count: max(1, min(2, digits)))
            if !uses24Hour, let count = Self.dayPeriodCount(ampm) {
                result += String(repeating: field.hourConversational ? "B" : "a", count: count)
            }
            return result
        }

        private static func adjustDayPeriod(in pattern: String, ampm: Int, conversational: Bool) -> String {
            let desiredCount = dayPeriodCount(ampm)
            let desiredLetter: Character = conversational ? "B" : "a"
            var result = ""
            var index = pattern.startIndex
            var inQuote = false
            while index < pattern.endIndex {
                let character = pattern[index]
                if character == "'" {
                    let next = pattern.index(after: index)
                    if inQuote, next < pattern.endIndex, pattern[next] == "'" {
                        result.append("''")
                        index = pattern.index(after: next)
                        continue
                    }
                    inQuote.toggle()
                    result.append(character)
                    index = next
                    continue
                }
                if !inQuote, character == "a" || character == "b" || character == "B" {
                    var end = index
                    while end < pattern.endIndex {
                        let current = pattern[end]
                        if current == "a" || current == "b" || current == "B" {
                            end = pattern.index(after: end)
                        } else {
                            break
                        }
                    }
                    if let count = desiredCount {
                        result.append(String(repeating: desiredLetter, count: count))
                    }
                    index = end
                    continue
                }
                result.append(character)
                index = pattern.index(after: index)
            }
            if ampm == 0 {
                result = result.trimmingCharacters(in: CharacterSet(charactersIn: " "))
                while result.contains("  ") {
                    result = result.replacingOccurrences(of: "  ", with: " ")
                }
            }
            return result
        }

        public func format(_ value: Date) -> String {
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.calendar = calendar
            formatter.timeZone = timeZone
            formatter.formattingContext = capitalizationContext.formattingContext
            if _fields.isEmpty {
                let dateStyle: DateStyle
                let timeStyle: TimeStyle
                if _dateStyle == nil && _timeStyle == nil {
                    dateStyle = .abbreviated
                    timeStyle = .shortened
                } else {
                    dateStyle = _dateStyle ?? .omitted
                    timeStyle = _timeStyle ?? .omitted
                }
                formatter.dateStyle = dateStyle.formatterStyle
                formatter.timeStyle = timeStyle.formatterStyle
            } else {
                let skeleton = _fields.map { self.skeleton(for: $0) }.joined()
                formatter.setLocalizedDateFormatFromTemplate(skeleton)
                if let hourField = _fields.first(where: { $0.hourDigits != nil }), let ampm = hourField.hourAMPM {
                    formatter.dateFormat = Self.adjustDayPeriod(
                        in: formatter.dateFormat,
                        ampm: ampm,
                        conversational: hourField.hourConversational
                    )
                }
            }
            return formatter.string(from: value)
        }
    }

    public struct AttributedStyle: Codable, Hashable, Sendable {
        fileprivate var formatStyle: Date.Encore13::FormatStyle?
        fileprivate var verbatimStyle: Date.Encore13::VerbatimFormatStyle?

        fileprivate init(format: Date.Encore13::FormatStyle) {
            self.formatStyle = format
            self.verbatimStyle = nil
        }

        fileprivate init(verbatim: Date.Encore13::VerbatimFormatStyle) {
            self.formatStyle = nil
            self.verbatimStyle = verbatim
        }

        public func format(_ value: Date) -> AttributedString {
            if let style = formatStyle {
                return AttributedString(style.format(value))
            }
            if let style = verbatimStyle {
                return AttributedString(style.format(value))
            }
            return AttributedString("")
        }

        public func locale(_ locale: Locale) -> Date.Encore13::AttributedStyle {
            var copy = self
            if let style = copy.formatStyle {
                copy.formatStyle = style.locale(locale)
            }
            if let style = copy.verbatimStyle {
                copy.verbatimStyle = style.locale(locale)
            }
            return copy
        }
    }

    public struct VerbatimFormatStyle: Codable, Hashable, Sendable {
        public var timeZone: TimeZone
        public var calendar: Calendar
        public var locale: Locale?
        fileprivate var formatString: Date.Encore13::FormatString

        private enum CodingKeys: String, CodingKey {
            case format, timeZone, calendar, locale
        }

        public init(
            format: Date.Encore13::FormatString,
            locale: Locale? = nil,
            timeZone: TimeZone,
            calendar: Calendar
        ) {
            self.formatString = format
            self.locale = locale
            self.timeZone = timeZone
            self.calendar = calendar
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let rawFormat = try container.decode(String.self, forKey: .format)
            self.formatString = Date.Encore13::FormatString(rawPattern: rawFormat)
            self.locale = try container.decodeIfPresent(Locale.self, forKey: .locale)
            self.timeZone = try container.decode(TimeZone.self, forKey: .timeZone)
            self.calendar = try container.decode(Calendar.self, forKey: .calendar)
        }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(formatString.rawPattern, forKey: .format)
            try container.encodeIfPresent(locale, forKey: .locale)
            try container.encode(timeZone, forKey: .timeZone)
            try container.encode(calendar, forKey: .calendar)
        }

        public var attributed: Date.Encore13::AttributedStyle {
            Date.Encore13::AttributedStyle(verbatim: self)
        }

        public func format(_ value: Date) -> String {
            let formatter = DateFormatter()
            formatter.locale = locale ?? Locale.autoupdatingCurrent
            formatter.calendar = calendar
            formatter.timeZone = timeZone
            formatter.dateFormat = formatString.rawPattern
            return formatter.string(from: value)
        }

        public func locale(_ locale: Locale) -> Date.Encore13::VerbatimFormatStyle {
            var copy = self
            copy.locale = locale
            return copy
        }
    }

    public struct FormatString: Hashable, Sendable, ExpressibleByStringInterpolation {
        fileprivate var rawPattern: String

        fileprivate init(rawPattern: String) {
            self.rawPattern = rawPattern
        }

        public init(stringInterpolation: StringInterpolation) {
            self.rawPattern = stringInterpolation.rawPattern
        }

        public init(stringLiteral value: String) {
            self.rawPattern = value
        }

        public typealias ExtendedGraphemeClusterLiteralType = String
        public typealias StringLiteralType = String
        public typealias UnicodeScalarLiteralType = String

        public struct StringInterpolation: StringInterpolationProtocol, Sendable {
            fileprivate var rawPattern: String

            public typealias StringLiteralType = String

            public init(literalCapacity: Int, interpolationCount: Int) {
                self.rawPattern = ""
                self.rawPattern.reserveCapacity(literalCapacity + interpolationCount)
            }

            public mutating func appendLiteral(_ literal: String) {
                rawPattern += literal
            }

            public mutating func appendInterpolation(era: Date.Encore13::FormatStyle.Symbol.Era) {
                rawPattern += era.pattern
            }

            public mutating func appendInterpolation(year: Date.Encore13::FormatStyle.Symbol.Year) {
                rawPattern += year.pattern
            }

            public mutating func appendInterpolation(yearForWeekOfYear: Date.Encore13::FormatStyle.Symbol.YearForWeekOfYear) {
                rawPattern += yearForWeekOfYear.pattern
            }

            public mutating func appendInterpolation(cyclicYear: Date.Encore13::FormatStyle.Symbol.CyclicYear) {
                rawPattern += cyclicYear.pattern
            }

            public mutating func appendInterpolation(quarter: Date.Encore13::FormatStyle.Symbol.Quarter) {
                rawPattern += quarter.pattern
            }

            public mutating func appendInterpolation(standaloneQuarter: Date.Encore13::FormatStyle.Symbol.StandaloneQuarter) {
                rawPattern += standaloneQuarter.pattern
            }

            public mutating func appendInterpolation(month: Date.Encore13::FormatStyle.Symbol.Month) {
                rawPattern += month.pattern
            }

            public mutating func appendInterpolation(standaloneMonth: Date.Encore13::FormatStyle.Symbol.StandaloneMonth) {
                rawPattern += standaloneMonth.pattern
            }

            public mutating func appendInterpolation(week: Date.Encore13::FormatStyle.Symbol.Week) {
                rawPattern += week.pattern
            }

            public mutating func appendInterpolation(day: Date.Encore13::FormatStyle.Symbol.Day) {
                rawPattern += day.pattern
            }

            public mutating func appendInterpolation(dayOfYear: Date.Encore13::FormatStyle.Symbol.DayOfYear) {
                rawPattern += dayOfYear.pattern
            }

            public mutating func appendInterpolation(weekday: Date.Encore13::FormatStyle.Symbol.Weekday) {
                rawPattern += weekday.pattern
            }

            public mutating func appendInterpolation(standaloneWeekday: Date.Encore13::FormatStyle.Symbol.StandaloneWeekday) {
                rawPattern += standaloneWeekday.pattern
            }

            public mutating func appendInterpolation(dayPeriod: Date.Encore13::FormatStyle.Symbol.DayPeriod) {
                rawPattern += dayPeriod.pattern
            }

            public mutating func appendInterpolation(hour: Date.Encore13::FormatStyle.Symbol.VerbatimHour) {
                rawPattern += hour.pattern
            }

            public mutating func appendInterpolation(minute: Date.Encore13::FormatStyle.Symbol.Minute) {
                rawPattern += minute.pattern
            }

            public mutating func appendInterpolation(second: Date.Encore13::FormatStyle.Symbol.Second) {
                rawPattern += second.pattern
            }

            public mutating func appendInterpolation(secondFraction: Date.Encore13::FormatStyle.Symbol.SecondFraction) {
                rawPattern += secondFraction.pattern
            }

            public mutating func appendInterpolation(timeZone: Date.Encore13::FormatStyle.Symbol.TimeZone) {
                rawPattern += timeZone.pattern
            }
        }
    }

    public func formatted(date: Date.Encore13::FormatStyle.DateStyle, time: Date.Encore13::FormatStyle.TimeStyle) -> String {
        Date.Encore13::FormatStyle(date: date, time: time).format(self)
    }

    public func formatted() -> String {
        Date.Encore13::FormatStyle().format(self)
    }

    public func formatted<F: _EncoreFormatStyle>(_ format: F) -> F.FormatOutput where F.FormatInput == Date {
        format.format(self)
    }
}

extension Date.Encore13::FormatStyle: FormatStyle {
    public typealias FormatInput = Date
    public typealias FormatOutput = String
}

extension Date.Encore13::AttributedStyle: FormatStyle {
    public typealias FormatInput = Date
    public typealias FormatOutput = AttributedString
}

extension Date.Encore13::VerbatimFormatStyle: FormatStyle {
    public typealias FormatInput = Date
    public typealias FormatOutput = String
}

extension FormatStyle where Self == Date.Encore13::FormatStyle {
    public static var dateTime: Date.Encore13::FormatStyle {
        Date.Encore13::FormatStyle()
    }
}

extension FormatStyle where Self == Date.Encore13::VerbatimFormatStyle {
    public static func verbatim(
        _ format: Date.Encore13::FormatString,
        locale: Locale? = nil,
        timeZone: TimeZone,
        calendar: Calendar
    ) -> Date.Encore13::VerbatimFormatStyle {
        Date.Encore13::VerbatimFormatStyle(format: format, locale: locale, timeZone: timeZone, calendar: calendar)
    }
}
