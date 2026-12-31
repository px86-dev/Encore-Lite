import Foundation

@main
struct DateFormatChecks {
    static func main() throws {
        let epoch = Date(timeIntervalSince1970: 0)
        let locale = Locale(identifier: "en_US_POSIX")
        let zone = TimeZone(secondsFromGMT: 0)!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let base = Date.Encore13::FormatStyle(
            locale: locale, calendar: calendar, timeZone: zone)
        let style = base.year().month().day()
        let expected = DateFormatter()
        expected.locale = locale
        expected.calendar = calendar
        expected.timeZone = zone
        expected.setLocalizedDateFormatFromTemplate("yMMMd")
        let rendered = style.format(epoch)
        precondition(rendered == expected.string(from: epoch))
        precondition(String(style.attributed.format(epoch).characters) == rendered)
        let data = try JSONEncoder().encode(style)
        let copy = try JSONDecoder().decode(Date.Encore13::FormatStyle.self, from: data)
        precondition(copy.format(epoch) == rendered)
        precondition(base.year().format(epoch) == "1970")
        precondition(base.locale(Locale(identifier: "fr_FR")).month().format(epoch) != base.month().format(epoch))
        let currency = Decimal.Encore13::FormatStyle.Currency(code: "USD", locale: locale)
        let amount = currency.format(Decimal(123))
        precondition(amount.contains("123.00"))
        print("DateFormatChecks passed")
    }
}
