import Foundation
import Testing
@testable import FarrierFlow

@Suite("Follow-up timing")
struct FollowUpTimingTests {
    @Test(arguments: [
        ("2026-10-22T12:00:00-04:00", "2026-10-17T09:00:00-04:00", FollowUpTiming.past(days: 5)),
        ("2026-10-22T12:00:00-04:00", "2026-10-22T09:00:00-04:00", .today),
        ("2026-10-22T12:00:00-04:00", "2026-10-25T09:00:00-04:00", .upcoming(days: 3)),
        ("2026-10-22T23:59:00-04:00", "2026-10-23T00:01:00-04:00", .upcoming(days: 1)),
        ("2026-03-08T00:30:00-05:00", "2026-03-09T00:15:00-04:00", .upcoming(days: 1)),
        ("2026-03-09T00:05:00-04:00", "2026-03-07T23:55:00-05:00", .past(days: 2)),
        ("2026-11-01T00:30:00-04:00", "2026-11-01T23:30:00-05:00", .today)
    ])
    func relativeTimingUsesLocalDaysAcrossMidnightAndDST(
        now: String, suggested: String, expected: FollowUpTiming
    ) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let formatter = ISO8601DateFormatter()
        let actual = FollowUpTiming(suggestedStart: try #require(formatter.date(from: suggested)),
            now: try #require(formatter.date(from: now)), calendar: calendar)
        #expect(actual == expected)
    }

    @Test(arguments: [
        (FollowUpTiming.past(days: 1), "Suggested 1 day ago"),
        (.past(days: 5), "Suggested 5 days ago"),
        (.today, "Suggested today"),
        (.upcoming(days: 1), "Suggested in 1 day"),
        (.upcoming(days: 3), "Suggested in 3 days")
    ])
    func englishTimingHandlesSingularAndPlural(timing: FollowUpTiming, expected: String) {
        var title = timing.title
        title.locale = Locale(identifier: "en_US")
        #expect(String(localized: title) == expected)
    }
}
