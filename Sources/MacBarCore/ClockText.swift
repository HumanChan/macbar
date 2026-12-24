// The words of a clock, written the way the macOS menu bar clock writes them in Simplified Chinese.
import Foundation

public struct ClockText: Equatable, Sendable {
    public static let gap = "  "

    /// 12月24日 周四
    public let day: String
    /// 下午 1:46
    public let time: String

    public var full: String { day + Self.gap + time }

    public init(_ date: Date, in zone: TimeZone) {
        day = Self.text(of: date, in: zone, format: "M月d日 EEE")
        // B names the part of the day (凌晨, 中午, 晚上…), as the system clock does; a would only say 上午 or 下午.
        time = Self.text(of: date, in: zone, format: "B h:mm")
    }

    public static func nextMinute(after date: Date) -> Date {
        let minute: TimeInterval = 60
        return Date(timeIntervalSinceReferenceDate: ((date.timeIntervalSinceReferenceDate / minute).rounded(.down) + 1) * minute)
    }

    static func text(of date: Date, in zone: TimeZone, format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh-Hans")
        formatter.timeZone = zone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}

/// Another time zone, described from where the user's clock is.
public struct ZoneText: Equatable, Sendable {
    public let city: String
    public let time: String
    /// 昨天，慢 13 小时
    public let difference: String

    public init(_ zone: TimeZone, at date: Date, comparedTo home: TimeZone) {
        city = Self.city(of: zone)
        time = ClockText(date, in: zone).time
        difference = "\(Self.dayName(of: zone, at: date, comparedTo: home))，\(Self.offset(of: zone, at: date, comparedTo: home))"
    }

    public static func city(of zone: TimeZone) -> String {
        let name = ClockText.text(of: .now, in: zone, format: "VVV")
        return name.isEmpty || name == "未知地点" ? zone.identifier : name
    }

    private static func dayName(of zone: TimeZone, at date: Date, comparedTo home: TimeZone) -> String {
        let there = ClockText.text(of: date, in: zone, format: "yyyyMMdd")
        let here = ClockText.text(of: date, in: home, format: "yyyyMMdd")
        if there == here { return "今天" }
        return there < here ? "昨天" : "明天"
    }

    private static func offset(of zone: TimeZone, at date: Date, comparedTo home: TimeZone) -> String {
        let minutes = (zone.secondsFromGMT(for: date) - home.secondsFromGMT(for: date)) / 60
        guard minutes != 0 else { return "时间相同" }
        let (hours, rest) = abs(minutes).quotientAndRemainder(dividingBy: 60)
        let parts = [hours > 0 ? "\(hours) 小时" : nil, rest > 0 ? "\(rest) 分" : nil].compactMap(\.self)
        return (minutes > 0 ? "快 " : "慢 ") + parts.joined(separator: " ")
    }
}
