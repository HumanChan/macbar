import Foundation
import Testing
@testable import MacBarCore

private let beijing = TimeZone(identifier: "Asia/Shanghai")!
private let newYork = TimeZone(identifier: "America/New_York")!

private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, in zone: TimeZone = beijing) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

@Suite struct ClockTextTests {
    @Test func looksLikeTheSystemClock() {
        let text = ClockText(date(2026, 12, 24, 12, 46), in: beijing)
        #expect(text.day == "12月24日 周四")
        #expect(text.time == "中午 12:46")
    }

    @Test func namesTheTimeOfDayAroundMidnight() {
        #expect(ClockText(date(2026, 12, 24, 0, 5), in: beijing).time == "凌晨 12:05")
        #expect(ClockText(date(2026, 12, 23, 23, 38), in: beijing).time == "晚上 11:38")
    }

    @Test func nextMinuteIsAlwaysAhead() {
        let start = date(2026, 12, 24, 0, 5)
        #expect(ClockText.nextMinute(after: start.addingTimeInterval(59.9)) == start.addingTimeInterval(60))
        #expect(ClockText.nextMinute(after: start) == start.addingTimeInterval(60))
    }
}

@Suite struct ZoneTextTests {
    @Test func newYorkInWinterIsThirteenHoursBehind() {
        let zone = ZoneText(newYork, at: date(2026, 12, 24, 12, 46), comparedTo: beijing)
        #expect(zone.city == "纽约")
        #expect(zone.time == "晚上 11:46")
        #expect(zone.difference == "昨天，慢 13 小时")
    }

    @Test func newYorkInSummerIsTwelveHoursBehind() {
        let zone = ZoneText(newYork, at: date(2026, 7, 1, 13), comparedTo: beijing)
        #expect(zone.difference == "今天，慢 12 小时")
    }

    @Test func halfHoursAndSameTime() {
        let noon = date(2026, 12, 24, 12)
        #expect(ZoneText(TimeZone(identifier: "Asia/Kolkata")!, at: noon, comparedTo: beijing).difference == "今天，慢 2 小时 30 分")
        #expect(ZoneText(TimeZone(identifier: "Asia/Tokyo")!, at: noon, comparedTo: beijing).difference == "今天，快 1 小时")
        #expect(ZoneText(TimeZone(identifier: "Asia/Singapore")!, at: noon, comparedTo: beijing).difference == "今天，时间相同")
    }

    @Test func aZoneWithoutACityShowsItsIdentifier() {
        #expect(ZoneText(TimeZone(identifier: "UTC")!, at: .now, comparedTo: beijing).city != "未知地点")
    }
}

@Suite struct LunarDayTests {
    @Test func ordinaryDay() {
        let lunar = LunarDay(date(2026, 12, 24, 12), in: beijing)
        #expect(lunar.full == "丙午年十一月十六")
        #expect(lunar.short == "十六")
    }

    @Test func newYearShowsTheMonth() {
        let lunar = LunarDay(date(2026, 2, 17, 12), in: beijing)
        #expect(lunar.full == "丙午年正月初一")
        #expect(lunar.short == "正月")
    }

    @Test func leapMonth() {
        let lunar = LunarDay(date(2025, 7, 25, 12), in: beijing)
        #expect(lunar.full == "乙巳年闰六月初一")
        #expect(lunar.short == "闰六月")
    }

    @Test func daysInTheTwentiesAndThirtieth() {
        #expect(LunarDay.dayNames.count == 30)
        #expect(LunarDay.dayNames[9] == "初十")
        #expect(LunarDay.dayNames[19] == "二十")
        #expect(LunarDay.dayNames[20] == "廿一")
        #expect(LunarDay.dayNames[29] == "三十")
    }
}

@Suite struct MonthGridTests {
    @Test func decemberStartingOnSunday() {
        let grid = MonthGrid(containing: date(2026, 12, 24, 1), in: beijing, firstWeekday: 1)
        #expect(grid.title == "2026年12月")
        #expect(grid.weekdays == ["日", "一", "二", "三", "四", "五", "六"])
        #expect(grid.days.count == 42)
        #expect(grid.days[0].number == 29)
        #expect(!grid.days[0].isInMonth)
        #expect(grid.days[2].number == 1)
        #expect(grid.days[2].isInMonth)
    }

    @Test func weeksOutsideTheMonthAreLeftOut() {
        #expect(MonthGrid(containing: date(2026, 12, 24), in: beijing, firstWeekday: 1).shownDays.count == 35)
        #expect(MonthGrid(containing: date(2026, 2, 1), in: beijing, firstWeekday: 1).shownDays.count == 28)
        #expect(MonthGrid(containing: date(2027, 5, 1), in: beijing, firstWeekday: 1).shownDays.count == 42)
    }

    @Test func weeksCanStartOnMonday() {
        let grid = MonthGrid(containing: date(2026, 12, 24), in: beijing, firstWeekday: 2)
        #expect(grid.weekdays.first == "一")
        #expect(grid.days[1].number == 1)
    }

    @Test func todayFollowsBeijingNotTheMac() {
        // Still the 23rd in New York.
        let now = date(2026, 12, 23, 13, in: newYork)
        let grid = MonthGrid(containing: now, in: beijing, firstWeekday: 1)
        #expect(grid.days.filter { grid.isSameDay($0.date, now) }.map(\.number) == [24])
    }

    @Test func turningPagesCrossesTheYear() {
        let grid = MonthGrid(containing: date(2026, 12, 31), in: beijing, firstWeekday: 1)
        #expect(grid.moved(byMonths: 1).title == "2027年1月")
        #expect(grid.moved(byMonths: 2).title == "2027年2月")
        #expect(grid.moved(byMonths: -12).title == "2025年12月")
    }
}
