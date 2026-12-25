import Foundation
import Testing
@testable import Tieba

@Suite
struct TiebaReadingTimeTests {
    @Test func defaultCalendarIsLocalGregorian() {
        let calendar = TiebaReadingTime.localGregorianCalendar
        #expect(calendar.identifier == .gregorian)
        #expect(calendar.timeZone.identifier == TimeZone.autoupdatingCurrent.identifier)
        let date = Date(timeIntervalSince1970: 1_735_689_600)
        #expect(TiebaReadingTime.absolute(date) == TiebaReadingTime.absolute(date, calendar: calendar))
    }

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return c
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0,
                      calendar: Calendar? = nil) -> Date {
        (calendar ?? self.calendar).date(from: DateComponents(year: year, month: month, day: day,
                                                               hour: hour, minute: minute, second: second))!
    }

    @Test func sameDayBoundariesAndFuture() {
        let now = date(2026, 12, 25, 21, 0)
        let cases: [(TimeInterval, String)] = [
            (-60, "刚刚"), (-61, "12-25 21:01"), (0, "刚刚"), (59, "刚刚"), (60, "1分钟前"),
            (3599, "59分钟前"), (3600, "1小时前"), (21599, "5小时前"), (21600, "今天 15:00")
        ]
        for (elapsed, expected) in cases {
            #expect(TiebaReadingTime.display(now.addingTimeInterval(-elapsed), now: now, calendar: calendar) == expected)
        }
    }

    @Test func midnightNewYearAndOlder() {
        let now = date(2027, 1, 1, 0, 0, 10)
        #expect(TiebaReadingTime.display(date(2026, 12, 31, 23, 59, 50), now: now, calendar: calendar) == "昨天 23:59")
        #expect(TiebaReadingTime.display(date(2026, 12, 30, 21, 2), now: now, calendar: calendar) == "2026-12-30 21:02")
        #expect(TiebaReadingTime.display(date(2027, 1, 2, 12, 10), now: now, calendar: calendar) == "01-02 12:10")
        let later = date(2027, 1, 9, 12, 0)
        #expect(TiebaReadingTime.display(date(2027, 1, 4, 0, 5), now: later, calendar: calendar) == "01-04 00:05")
    }

    @Test func daylightSavingUsesActualElapsedAndCalendarDay() {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        let spring = date(2026, 3, 8, 3, 15, calendar: c)
        let before = date(2026, 3, 8, 1, 45, calendar: c)
        #expect(TiebaReadingTime.display(before, now: spring, calendar: c) == "30分钟前")
        let midnight = date(2026, 3, 8, 0, 01, calendar: c)
        #expect(TiebaReadingTime.display(midnight.addingTimeInterval(-120), now: midnight, calendar: c) == "昨天 23:59")
    }

    @Test func missingAndInvalidAreOmittedAndLegacyHistoryDecodes() throws {
        #expect(TiebaReadingTime.display(nil) == nil)
        #expect(TiebaReadingTime.display(Date(timeIntervalSince1970: 0)) == nil)
        #expect(TiebaReadingTime.date(fromUnixSeconds: .infinity) == nil)
        #expect(TiebaReadingTime.date(fromUnixSeconds: -1) == nil)
        let legacy = Data("""
            {"id":1,"forumName":"测试","title":"旧历史","summary":"","authorName":"作者","replyCount":0,"agreeCount":0,"createdAt":700000000}
            """.utf8)
        let snapshot = try JSONDecoder().decode(LocalThreadSnapshot.self, from: legacy)
        #expect(snapshot.threadSummary.createdAt != nil)
        let missing = ThreadSummary(id: 2, forumName: "测试", title: "未知", summary: "", authorName: "", avatarURL: nil, replyCount: 0, agreeCount: 0, createdAt: nil)
        let restored = try JSONDecoder().decode(LocalThreadSnapshot.self, from: JSONEncoder().encode(LocalThreadSnapshot(thread: missing)))
        #expect(restored.threadSummary.createdAt == nil)
    }
}
