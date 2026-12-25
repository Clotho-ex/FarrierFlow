import Foundation

nonisolated struct RecordDateFormatter {
    let now: Date
    let calendar: Calendar
    let locale: Locale
    let timeZone: TimeZone

    init(now: Date, calendar: Calendar, locale: Locale, timeZone: TimeZone) {
        var calendar = calendar
        calendar.timeZone = timeZone
        self.now = now
        self.calendar = calendar
        self.locale = locale
        self.timeZone = timeZone
    }

    func date(_ value: Date, includesWeekday: Bool = false) -> String {
        let monthAndDay = style.month(.abbreviated).day()
        let dateStyle = calendar.isDate(value, equalTo: now, toGranularity: .year)
            ? monthAndDay
            : monthAndDay.year()
        let day = value.formatted(dateStyle)
        guard includesWeekday else { return day }
        return "\(day) \(value.formatted(style.weekday(.abbreviated)))"
    }

    func time(_ value: Date) -> String {
        value.formatted(Date.FormatStyle(
            time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone
        ))
    }

    func dateTime(_ value: Date, includesWeekday: Bool = true) -> String {
        "\(date(value, includesWeekday: includesWeekday)) \(time(value))"
    }

    func dateTimeInterval(from start: Date, to end: Date) -> String {
        guard end > start else { return dateTime(start) }
        guard calendar.isDate(start, inSameDayAs: end) else {
            return "\(dateTime(start)) – \(dateTime(end))"
        }
        let interval = Date.IntervalFormatStyle(
            date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone
        )
        return "\(date(start, includesWeekday: true)) \((start..<end).formatted(interval))"
    }

    private var style: Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: calendar, timeZone: timeZone)
    }
}

nonisolated struct AppointmentDateDisplay {
    let time: String
    let zone: String?
    let barnDate: String?
    private let start: Date
    private let formatter: RecordDateFormatter

    var accessibilityTime: String {
        [barnDate, time, zone].compactMap { $0 }.joined(separator: " ")
    }

    var dateTimeWithZone: String {
        [formatter.date(start, includesWeekday: true), time, zone].compactMap { $0 }.joined(separator: " ")
    }

    init(start: Date, now: Date, savedTimeZone: String?, calendar: Calendar, locale: Locale) {
        let timeZone = savedTimeZone.flatMap(TimeZone.init(identifier:)) ?? calendar.timeZone
        let formatter = RecordDateFormatter(now: now, calendar: calendar, locale: locale, timeZone: timeZone)
        self.start = start
        self.formatter = formatter
        time = formatter.time(start)
        let day: Set<Calendar.Component> = [.era, .year, .month, .day]
        if timeZone != calendar.timeZone {
            zone = timeZone.abbreviation(for: start) ?? timeZone.identifier
            barnDate = calendar.dateComponents(day, from: start) == formatter.calendar.dateComponents(day, from: start)
                ? nil : formatter.date(start, includesWeekday: true)
        } else {
            zone = nil
            barnDate = nil
        }
    }
}
