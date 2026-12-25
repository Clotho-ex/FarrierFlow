import Foundation
import Testing
@testable import FarrierFlow

struct RecordDateFormatterTests {
    @Test
    func formatsAbbreviatedDateWithWeekdayAndIncludesYearForOtherYears() throws {
        let iso8601 = ISO8601DateFormatter()
        let now = try #require(iso8601.date(from: "2026-12-20T12:00:00Z"))
        let previous = try #require(iso8601.date(from: "2025-12-20T12:00:00Z"))
        let timeZone = try #require(TimeZone(secondsFromGMT: 0))
        let formatter = RecordDateFormatter(
            now: now, calendar: Calendar(identifier: .gregorian),
            locale: Locale(identifier: "en_US"), timeZone: timeZone
        )

        #expect(formatter.date(now) == "Dec 20 Sun")
        #expect(formatter.date(previous) == "Dec 20, 2025 Sat")
    }

    @Test
    func crossZoneAppointmentAddsItsBarnDateAndZoneToTheSpokenTime() throws {
        let iso8601 = ISO8601DateFormatter()
        let now = try #require(iso8601.date(from: "2026-07-12T16:00:00Z"))
        let crossDay = try #require(iso8601.date(from: "2026-07-13T06:30:00Z"))
        let sameDay = try #require(iso8601.date(from: "2026-07-13T18:30:00Z"))
        let barnZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let locale = Locale(identifier: "en_GB")
        let barnDate = AppointmentDateDisplay(start: crossDay, now: now, savedTimeZone: barnZone.identifier,
            calendar: calendar, locale: locale)
        let barnFormatter = RecordDateFormatter(now: now, calendar: calendar, locale: locale, timeZone: barnZone)

        #expect(barnDate.time == "23:30")
        #expect(barnDate.date == "12 Jul Sun")
        #expect(barnDate.barnDate == barnDate.date)
        #expect(barnDate.zone == barnZone.abbreviation(for: crossDay))
        #expect(barnDate.accessibilityTime == "\(barnFormatter.date(crossDay, includesWeekday: true)) 23:30 \(barnDate.zone ?? "")")
        let commonDate = AppointmentDateDisplay(start: sameDay, now: now, savedTimeZone: barnZone.identifier,
            calendar: calendar, locale: locale)
        #expect(commonDate.date == "13 Jul Mon")
        #expect(commonDate.barnDate == nil)
        #expect(commonDate.zone != nil)

        for savedZone in [nil, "Invalid/Zone", calendar.timeZone.identifier] as [String?] {
            let fallback = AppointmentDateDisplay(start: crossDay, now: now, savedTimeZone: savedZone,
                calendar: calendar, locale: locale)
            #expect(fallback.barnDate == nil)
            #expect(fallback.zone == nil)
            #expect(fallback.accessibilityTime == fallback.time)
        }
    }

    @Test
    func savedZoneDeterminesBothTheDisplayedDayAndTheCurrentYear() throws {
        let iso8601 = ISO8601DateFormatter()
        let now = try #require(iso8601.date(from: "2027-01-01T02:00:00Z"))
        let appointment = try #require(iso8601.date(from: "2026-12-31T23:00:00Z"))
        let locale = Locale(identifier: "en_GB")
        let calendar = Calendar(identifier: .gregorian)
        let newYork = try #require(TimeZone(identifier: "America/New_York"))
        let london = try #require(TimeZone(identifier: "Europe/London"))
        let saved = RecordDateFormatter(now: now, calendar: calendar, locale: locale, timeZone: newYork)
        let local = RecordDateFormatter(now: now, calendar: calendar, locale: locale, timeZone: london)

        #expect(saved.date(appointment) == "31 Dec Thu")
        #expect(saved.time(appointment) == "18:00")
        #expect(local.date(appointment).contains("2026"))
        #expect(local.time(appointment) == "23:00")
    }
}
