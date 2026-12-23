import Foundation
import Testing
@testable import FarrierFlow

struct RefreshPullFeedbackTests {
    @Test
    func onlyOverscrollCrossingANewDetentProducesATick() {
        var feedback = RefreshPullFeedback(restingSince: 0)
        let events: [(CGFloat, TimeInterval, Bool)] = [
            (12, 0.20, true), (24, 0.22, false), (36, 0.26, true),
            (25, 0.32, false), (37, 0.38, false), (48, 0.40, true),
            (60, 0.47, true), (72, 0.54, false), (118, 0.6, false), (60, 0.66, false),
            (0, 0.7, false), (12, 0.85, true)
        ]
        for (distance, time, expected) in events {
            let detent = RefreshPullFeedback.detent(forOverscroll: distance)
            let emitted = feedback.advance(to: detent, at: time)
            #expect(emitted == expected)
        }
    }

    @Test
    func scrollingBackThroughTheTopDoesNotTickDuringTheBounce() {
        var feedback = RefreshPullFeedback(restingSince: 0)
        let events: [(CGFloat, TimeInterval, Bool)] = [
            (-42, 0.2, false), (0, 0.5, false), (12, 0.52, false),
            (24, 0.62, false), (36, 0.73, false), (0, 0.9, false), (12, 1.1, true)
        ]
        for (distance, time, expected) in events {
            let detent = RefreshPullFeedback.detent(forOverscroll: distance)
            let emitted = feedback.advance(to: detent, at: time)
            #expect(emitted == expected)
        }
    }
}
