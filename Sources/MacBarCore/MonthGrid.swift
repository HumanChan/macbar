// One page of the calendar: six weeks around a month, with the lunar date of each day.
import Foundation

public struct LunarDay: Equatable, Sendable {
    /// 丙午年十一月十六
    public let full: String
    /// What fits under a day: the day, or the month on its first day.
    public let short: String

    private static let stems = Array("甲乙丙丁戊己庚辛壬癸")
    private static let branches = Array("子丑寅卯辰巳午未申酉戌亥")
    private static let monthNames = ["正月", "二月", "三月", "四月", "五月", "六月", "七月", "八月", "九月", "十月", "十一月", "腊月"]
    static let dayNames: [String] = {
        let digits = ["一", "二", "三", "四", "五", "六", "七", "八", "九"]
        return digits.map { "初\($0)" } + ["初十"] + digits.map { "十\($0)" } + ["二十"] + digits.map { "廿\($0)" } + ["三十"]
    }()

    public init(_ date: Date, in zone: TimeZone) {
        var calendar = Calendar(identifier: .chinese)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        // The year is counted 1...60 within its cycle.
        let year = (parts.year ?? 1) - 1
        let month = (parts.isLeapMonth == true ? "闰" : "") + Self.monthNames[(parts.month ?? 1) - 1]
        let day = parts.day ?? 1
        let dayName = Self.dayNames[day - 1]
        full = "\(Self.stems[year % Self.stems.count])\(Self.branches[year % Self.branches.count])年\(month)\(dayName)"
        short = day == 1 ? month : dayName
    }
}

public struct MonthGrid: Equatable, Sendable {
    public struct Day: Identifiable, Equatable, Sendable {
        public let date: Date
        public let number: Int
        public let isInMonth: Bool
        public let lunar: LunarDay
        public var id: Date { date }
    }

    private static let gridDays = 42
    private static let weekLength = 7
    private static let weekdayNames = ["日", "一", "二", "三", "四", "五", "六"]

    public let title: String
    public let weekdays: [String]
    public let days: [Day]

    private let firstOfMonth: Date
    private let calendar: Calendar

    /// - Parameter firstWeekday: 1 is Sunday, as in `Calendar`.
    public init(containing date: Date, in zone: TimeZone, firstWeekday: Int) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        calendar.firstWeekday = firstWeekday
        self.init(containing: date, calendar: calendar)
    }

    private init(containing date: Date, calendar: Calendar) {
        self.calendar = calendar
        let first = calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
        firstOfMonth = first
        title = ClockText.text(of: first, in: calendar.timeZone, format: "yyyy年M月")
        let shift = calendar.firstWeekday - 1
        weekdays = Array(Self.weekdayNames[shift...] + Self.weekdayNames[..<shift])
        let leading = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        days = (0..<Self.gridDays).compactMap { index in
            guard let day = calendar.date(byAdding: .day, value: index - leading, to: first) else { return nil }
            return Day(
                date: day, number: calendar.component(.day, from: day),
                isInMonth: calendar.isDate(day, equalTo: first, toGranularity: .month),
                lunar: LunarDay(day, in: calendar.timeZone))
        }
    }

    /// Without the weeks that lie entirely in the next month.
    public var shownDays: ArraySlice<Day> {
        let count = (days.lastIndex(where: \.isInMonth) ?? days.count - 1) + 1
        return days.prefix((count + Self.weekLength - 1) / Self.weekLength * Self.weekLength)
    }

    public func moved(byMonths months: Int) -> MonthGrid {
        MonthGrid(containing: calendar.date(byAdding: .month, value: months, to: firstOfMonth) ?? firstOfMonth, calendar: calendar)
    }

    public func isSameDay(_ first: Date, _ second: Date) -> Bool { calendar.isDate(first, inSameDayAs: second) }
    public func contains(_ date: Date) -> Bool { calendar.isDate(date, equalTo: firstOfMonth, toGranularity: .month) }
}
