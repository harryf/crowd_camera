import Foundation
import Testing
@testable import CrowdCore

@Suite struct CountdownTests {
    @Test func waitStaysBetweenNoneAndAMinute() {
        #expect(Countdown.clamp(-5) == 0)
        #expect(Countdown.clamp(0) == 0)
        #expect(Countdown.clamp(10) == 10)
        #expect(Countdown.clamp(600) == 60)
        #expect(Countdown.usual == 10)
    }

    @Test func countsWholeSecondsDownToNothing() {
        let tap = Date(timeIntervalSince1970: 1000)
        let end = tap.addingTimeInterval(10)
        #expect(Countdown.left(until: end, now: tap) == 10)
        #expect(Countdown.left(until: end, now: tap.addingTimeInterval(0.1)) == 10)
        #expect(Countdown.left(until: end, now: tap.addingTimeInterval(9.2)) == 1)
        #expect(Countdown.left(until: end, now: tap.addingTimeInterval(10)) == 0)
        #expect(Countdown.left(until: end, now: tap.addingTimeInterval(15)) == 0)
    }
}
