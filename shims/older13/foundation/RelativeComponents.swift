// Foundation seam: iOS 15's date relative and components format styles, using iOS 13's formatters.
import Foundation

extension Date {
    public struct RelativeFormatStyle: Codable, Hashable, Sendable {
        public struct UnitsStyle: Codable, Hashable, Sendable {
            fileprivate enum Value: String, Codable, Hashable, Sendable {
                case wide, spellOut, abbreviated, narrow
            }

            fileprivate let value: Value

            fileprivate init(_ value: Value) {
                self.value = value
            }

            public static var wide: Date.Encore13::RelativeFormatStyle.UnitsStyle { .init(.wide) }
            public static var spellOut: Date.Encore13::RelativeFormatStyle.UnitsStyle { .init(.spellOut) }
            public static var abbreviated: Date.Encore13::RelativeFormatStyle.UnitsStyle { .init(.abbreviated) }
            public static var narrow: Date.Encore13::RelativeFormatStyle.UnitsStyle { .init(.narrow) }

            public static func == (a: Date.Encore13::RelativeFormatStyle.UnitsStyle, b: Date.Encore13::RelativeFormatStyle.UnitsStyle) -> Bool {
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

            fileprivate var formatterStyle: RelativeDateTimeFormatter.UnitsStyle {
                switch value {
                case .wide: return .full
                case .spellOut: return .spellOut
                case .abbreviated: return .short
                case .narrow: return .abbreviated
                }
            }
        }

        public struct Presentation: Codable, Hashable, Sendable {
            fileprivate enum Value: String, Codable, Hashable, Sendable {
                case numeric, named
            }

            fileprivate let value: Value

            fileprivate init(_ value: Value) {
                self.value = value
            }

            public static var numeric: Date.Encore13::RelativeFormatStyle.Presentation { .init(.numeric) }
            public static var named: Date.Encore13::RelativeFormatStyle.Presentation { .init(.named) }

            public static func == (a: Date.Encore13::RelativeFormatStyle.Presentation, b: Date.Encore13::RelativeFormatStyle.Presentation) -> Bool {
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

            fileprivate var formatterStyle: RelativeDateTimeFormatter.DateTimeStyle {
                switch value {
                case .numeric: return .numeric
                case .named: return .named
                }
            }
        }

        public var presentation: Date.Encore13::RelativeFormatStyle.Presentation
        public var unitsStyle: Date.Encore13::RelativeFormatStyle.UnitsStyle
        public var capitalizationContext: FormatStyleCapitalizationContext
        public var locale: Locale
        public var calendar: Calendar

        private enum CodingKeys: String, CodingKey {
            case presentation, unitsStyle, capitalizationContext, locale, calendar
        }

        public init(
            presentation: Date.Encore13::RelativeFormatStyle.Presentation = .numeric,
            unitsStyle: Date.Encore13::RelativeFormatStyle.UnitsStyle = .wide,
            locale: Locale = .autoupdatingCurrent,
            calendar: Calendar = .autoupdatingCurrent,
            capitalizationContext: FormatStyleCapitalizationContext = .unknown
        ) {
            self.presentation = presentation
            self.unitsStyle = unitsStyle
            self.locale = locale
            self.calendar = calendar
            self.capitalizationContext = capitalizationContext
        }

        public func format(_ destDate: Date) -> String {
            let formatter = RelativeDateTimeFormatter()
            formatter.locale = locale
            formatter.calendar = calendar
            formatter.dateTimeStyle = presentation.formatterStyle
            formatter.unitsStyle = unitsStyle.formatterStyle
            formatter.formattingContext = capitalizationContext.formattingContext
            return formatter.localizedString(for: destDate, relativeTo: Date())
        }

        public func locale(_ locale: Locale) -> Date.Encore13::RelativeFormatStyle {
            var copy = self
            copy.locale = locale
            return copy
        }
    }
}

extension Date.Encore13::RelativeFormatStyle: FormatStyle {
    public typealias FormatInput = Date
    public typealias FormatOutput = String
}

extension FormatStyle where Self == Date.Encore13::RelativeFormatStyle {
    public static func relative(
        presentation: Date.Encore13::RelativeFormatStyle.Presentation,
        unitsStyle: Date.Encore13::RelativeFormatStyle.UnitsStyle = .wide
    ) -> Self {
        Date.Encore13::RelativeFormatStyle(presentation: presentation, unitsStyle: unitsStyle)
    }
}

extension Date {
    public struct ComponentsFormatStyle: Codable, Hashable, Sendable {
        public struct Field: Codable, Hashable, Sendable {
            fileprivate enum Value: String, Codable, Hashable, Sendable {
                case year, month, week, day, hour, minute, second
            }

            fileprivate let value: Value

            fileprivate init(_ value: Value) {
                self.value = value
            }

            public static var year: Date.Encore13::ComponentsFormatStyle.Field { .init(.year) }
            public static var month: Date.Encore13::ComponentsFormatStyle.Field { .init(.month) }
            public static var week: Date.Encore13::ComponentsFormatStyle.Field { .init(.week) }
            public static var day: Date.Encore13::ComponentsFormatStyle.Field { .init(.day) }
            public static var hour: Date.Encore13::ComponentsFormatStyle.Field { .init(.hour) }
            public static var minute: Date.Encore13::ComponentsFormatStyle.Field { .init(.minute) }
            public static var second: Date.Encore13::ComponentsFormatStyle.Field { .init(.second) }

            public static func == (a: Date.Encore13::ComponentsFormatStyle.Field, b: Date.Encore13::ComponentsFormatStyle.Field) -> Bool {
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

            fileprivate var calendarUnit: NSCalendar.Unit {
                switch value {
                case .year: return .year
                case .month: return .month
                case .week: return .weekOfMonth
                case .day: return .day
                case .hour: return .hour
                case .minute: return .minute
                case .second: return .second
                }
            }
        }

        public struct Style: Codable, Hashable, Sendable {
            fileprivate enum Value: String, Codable, Hashable, Sendable {
                case wide, abbreviated, condensedAbbreviated, narrow, spellOut
            }

            fileprivate let value: Value

            fileprivate init(_ value: Value) {
                self.value = value
            }

            public static var wide: Date.Encore13::ComponentsFormatStyle.Style { .init(.wide) }
            public static var abbreviated: Date.Encore13::ComponentsFormatStyle.Style { .init(.abbreviated) }
            public static var condensedAbbreviated: Date.Encore13::ComponentsFormatStyle.Style { .init(.condensedAbbreviated) }
            public static var narrow: Date.Encore13::ComponentsFormatStyle.Style { .init(.narrow) }
            public static var spellOut: Date.Encore13::ComponentsFormatStyle.Style { .init(.spellOut) }

            public static func == (a: Date.Encore13::ComponentsFormatStyle.Style, b: Date.Encore13::ComponentsFormatStyle.Style) -> Bool {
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

            fileprivate var formatterStyle: DateComponentsFormatter.UnitsStyle {
                switch value {
                case .wide: return .full
                case .abbreviated: return .abbreviated
                case .condensedAbbreviated: return .short
                case .narrow: return .abbreviated
                case .spellOut: return .spellOut
                }
            }
        }

        public var style: Date.Encore13::ComponentsFormatStyle.Style
        public var fields: Set<Date.Encore13::ComponentsFormatStyle.Field>?
        public var calendar: Calendar
        public var locale: Locale

        private enum CodingKeys: String, CodingKey {
            case style, fields, calendar, locale
        }

        public init(
            style: Date.Encore13::ComponentsFormatStyle.Style,
            locale: Locale = .autoupdatingCurrent,
            calendar: Calendar = .autoupdatingCurrent,
            fields: Set<Date.Encore13::ComponentsFormatStyle.Field>? = nil
        ) {
            self.style = style
            self.locale = locale
            self.calendar = calendar
            self.fields = fields
        }

        public func format(_ v: Range<Date>) -> String {
            let formatter = DateComponentsFormatter()
            var localized = calendar
            localized.locale = locale
            formatter.calendar = localized
            if let fields = fields {
                var units: NSCalendar.Unit = []
                for field in fields {
                    units.insert(field.calendarUnit)
                }
                formatter.allowedUnits = units
            } else {
                formatter.allowedUnits = [.year, .month, .weekOfMonth, .day, .hour, .minute, .second]
            }
            formatter.unitsStyle = style.formatterStyle
            return formatter.string(from: v.lowerBound, to: v.upperBound) ?? ""
        }

        public func calendar(_ calendar: Calendar) -> Date.Encore13::ComponentsFormatStyle {
            var copy = self
            copy.calendar = calendar
            return copy
        }

        public func locale(_ locale: Locale) -> Date.Encore13::ComponentsFormatStyle {
            var copy = self
            copy.locale = locale
            return copy
        }
    }
}

extension Date.Encore13::ComponentsFormatStyle: FormatStyle {
    public typealias FormatInput = Range<Date>
    public typealias FormatOutput = String
}

extension FormatStyle where Self == Date.Encore13::ComponentsFormatStyle {
    public static func components(
        style: Date.Encore13::ComponentsFormatStyle.Style,
        fields: Set<Date.Encore13::ComponentsFormatStyle.Field>? = nil
    ) -> Self {
        Date.Encore13::ComponentsFormatStyle(style: style, fields: fields)
    }

    public static var timeDuration: Date.Encore13::ComponentsFormatStyle {
        Date.Encore13::ComponentsFormatStyle(style: .abbreviated, fields: [.hour, .minute, .second])
    }
}
