// A month on Beijing's calendar, with lunar dates.
import AppKit
import MacBarCore
import SwiftUI

struct CalendarView: View {
    let onOpenCalendarApp: () -> Void

    @State private var month = MonthGrid(containing: .now, in: ClockItem.zone, firstWeekday: Calendar.current.firstWeekday)

    private static let width: CGFloat = 252
    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(spacing: 6) {
                header(now: context.date)
                LazyVGrid(columns: Self.columns, spacing: 0) {
                    ForEach(month.weekdays, id: \.self) { Text($0).font(.caption2).foregroundStyle(.secondary) }
                    ForEach(month.shownDays) { day in DayCell(day: day, isToday: month.isSameDay(day.date, context.date)) }
                }
                footer(now: context.date)
            }
            .glassModule()
        }
        .frame(width: Self.width)
    }

    private func header(now: Date) -> some View {
        HStack(spacing: 0) {
            Text(month.title).font(.callout.weight(.semibold)).monospacedDigit()
            Spacer()
            if !month.contains(now) {
                Button("今天") { month = MonthGrid(containing: now, in: ClockItem.zone, firstWeekday: Calendar.current.firstWeekday) }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .padding(.trailing, 4)
            }
            turn("上个月", symbol: "chevron.left", by: -1)
            turn("下个月", symbol: "chevron.right", by: 1)
        }
        .padding(.leading, 6)
    }

    private func footer(now: Date) -> some View {
        HStack {
            Text(LunarDay(now, in: ClockItem.zone).full).foregroundStyle(.secondary)
            Spacer()
            Button("打开日历", action: onOpenCalendarApp).buttonStyle(.borderless)
        }
        .font(.caption)
        .padding(.horizontal, 6)
    }

    private func turn(_ label: String, symbol: String, by months: Int) -> some View {
        Button { month = month.moved(byMonths: months) } label: {
            Image(systemName: symbol).font(.caption.weight(.bold)).frame(width: 24, height: 22).contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}

private struct DayCell: View {
    let day: MonthGrid.Day
    let isToday: Bool

    var body: some View {
        VStack(spacing: 0) {
            Text("\(day.number)").font(.system(size: 12, weight: isToday ? .semibold : .regular)).monospacedDigit()
            Text(day.lunar.short).font(.system(size: 8)).opacity(0.75).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(isToday ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .frame(width: 30, height: 30)
        .background { if isToday { Circle().fill(Color.accentColor) } }
        .opacity(day.isInMonth ? 1 : 0.35)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(ClockText(day.date, in: ClockItem.zone).day)，农历\(day.lunar.full)\(isToday ? "，今天" : "")")
    }
}
