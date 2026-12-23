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

        #expect(formatter.date(now, includesWeekday: true) == "Dec 20 Sun")
        #expect(formatter.date(previous).contains("2025"))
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

        #expect(saved.date(appointment) == "31 Dec")
        #expect(saved.time(appointment) == "18:00")
        #expect(local.date(appointment).contains("2026"))
        #expect(local.time(appointment) == "23:00")
    }
}
