import Testing
import Foundation
@testable import CarSpot

struct CaptureQuotaTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.firstWeekday = 2  // lunedì
        return calendar
    }

    private func date(_ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))!
    }

    @Test func dailyLimitAndReset() {
        var quota = CaptureQuota()
        for _ in 0..<5 { quota.record(at: date(12)) }   // giovedì
        let usage = quota.usage(isPro: false, now: date(12, 18), calendar: calendar)
        #expect(!usage.canCapture)
        #expect(usage.dailyFraction == 1)
        #expect(usage.resetsAt == date(13, 0))
        // Il giorno dopo si riparte, la settimana no.
        let tomorrow = quota.usage(isPro: false, now: date(13), calendar: calendar)
        #expect(tomorrow.canCapture)
        #expect(tomorrow.usedThisWeek == 5)
    }

    @Test func weeklyLimitResetsOnMonday() {
        var quota = CaptureQuota()
        for day in 9...13 { for _ in 0..<5 { quota.record(at: date(day)) } }  // lun–ven
        let saturday = quota.usage(isPro: false, now: date(14), calendar: calendar)
        #expect(!saturday.canCapture)
        #expect(saturday.resetsAt == date(16, 0))
        #expect(quota.usage(isPro: false, now: date(16), calendar: calendar).canCapture)
    }

    @Test func proHasFiveTimesTheLimit() {
        var quota = CaptureQuota()
        for _ in 0..<5 { quota.record(at: date(12)) }
        let usage = quota.usage(isPro: true, now: date(12), calendar: calendar)
        #expect(usage.canCapture)
        #expect(usage.dailyLimit == 25)
        #expect(usage.weeklyLimit == 125)
    }
}
