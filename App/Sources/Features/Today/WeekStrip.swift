import SwiftData
import SwiftUI

/// A swipeable strip of weeks. Each day shows how far through the calorie target it got and
/// whether a training session was logged.
struct WeekStrip: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption2) private var stripHeight = 76.0
    @Binding var selection: Date
    @State private var visibleWeek: Date?

    private let weeks: [Date]

    init(selection: Binding<Date>) {
        _selection = selection
        let calendar = Calendar.current
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: .now)?.start ?? Date.now.dayStart
        // A year back, and one week ahead for planning.
        weeks = (-52...1).compactMap { calendar.date(byAdding: .weekOfYear, value: $0, to: thisWeek) }
    }

    var body: some View {
        if typeSize.isAccessibilitySize {
            let week = weekStart(of: selection)
            VStack(spacing: Space.xs) {
                HStack {
                    weekButton(offset: -7, symbol: "chevron.left", label: "Previous week", enabled: week != weeks.first)
                    Spacer(minLength: Space.xxs)
                    weekTitle(week)
                    Spacer(minLength: Space.xxs)
                    weekButton(offset: 7, symbol: "chevron.right", label: "Next week", enabled: week != weeks.last)
                }
                .screenPadding()
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        WeekRow(weekStart: week, selection: $selection)
                    }
                    .scrollIndicators(.hidden)
                    .onChange(of: selection, initial: true) { _, date in proxy.scrollTo(date.dayStart, anchor: .center) }
                }
            }
        } else {
            pagedWeeks
        }
    }

    private func weekButton(offset: Int, symbol: String, label: String, enabled: Bool) -> some View {
        Button { selection = selection.addingDays(offset) } label: {
            Image(systemName: symbol).frame(width: 44, height: 44)
        }
        .accessibilityLabel(label)
        .disabled(!enabled)
    }

    /// The week as a range, so it never reads as a single selected date. It drops to two centred lines
    /// at the largest sizes, where one line will not fit between the chevrons.
    private func weekTitle(_ week: Date) -> some View {
        // Two strings joined, not an interval style, which would add the year across a year boundary.
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        let start = week.formatted(style)
        let end = week.addingDays(6).formatted(style)
        return ViewThatFits(in: .horizontal) {
            Text("\(start) \u{2013} \(end)")
            VStack(spacing: 0) {
                Text("\(start) \u{2013}")
                Text(end)
            }
        }
        .font(.metricCaption)
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Week beginning \(week.formatted(.dateTime.day().month(.wide)))")
    }

    /// The day in the week starting `week` with the same weekday as `date`. Future days stay
    /// selectable because the strip shows one planning week ahead, so this is not capped at today.
    nonisolated static func sameWeekday(as date: Date, inWeekStarting week: Date, calendar: Calendar = .current) -> Date {
        let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date.dayStart
        let offset = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: date)).day ?? 0
        return calendar.date(byAdding: .day, value: min(max(offset, 0), 6), to: week) ?? week
    }

    private var pagedWeeks: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(weeks, id: \.self) { week in
                    WeekRow(weekStart: week, selection: $selection)
                        .containerRelativeFrame(.horizontal)
                        .id(week)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .scrollPosition(id: $visibleWeek)
        .frame(height: stripHeight)
        .onAppear { visibleWeek = weekStart(of: selection) }
        .onChange(of: selection) { _, newValue in
            let week = weekStart(of: newValue)
            if week != visibleWeek {
                withAnimation(.snappy) { visibleWeek = week }
            }
        }
        // Once a swipe settles on another week, select the same weekday there, as Calendar does. It waits
        // for .idle so a half drag, or the animated jump from the Today button, never changes the day
        // partway through. After a programmatic scroll the selection is already in the visible week.
        .onScrollPhaseChange { _, phase in
            guard phase == .idle, let week = visibleWeek, week != weekStart(of: selection) else { return }
            withAnimation(.snappy) { selection = Self.sameWeekday(as: selection, inWeekStarting: week) }
        }
    }

    private func weekStart(of date: Date) -> Date {
        Calendar.current.dateInterval(of: .weekOfYear, for: date)?.start ?? date.dayStart
    }
}

private struct WeekRow: View {
    let weekStart: Date
    @Binding var selection: Date
    @Query private var logs: [FoodLog]
    @Query private var workouts: [Workout]
    @Query private var profiles: [Profile]

    init(weekStart: Date, selection: Binding<Date>) {
        self.weekStart = weekStart
        _selection = selection
        let start = weekStart
        let end = weekStart.addingDays(6)
        _logs = Query(filter: #Predicate<FoodLog> { $0.day >= start && $0.day <= end })
        _workouts = Query(filter: #Predicate<Workout> { $0.day >= start && $0.day <= end })
    }

    var body: some View {
        let target = profiles.first?.kcalTarget ?? 2700
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { offset in
                let date = weekStart.addingDays(offset)
                let kcal = logs.filter { $0.day == date }.reduce(0) { $0 + $1.kcal }
                let trained = workouts.contains { $0.day == date && $0.kind.countsAsTraining }
                DayCell(
                    date: date,
                    progress: target > 0 ? kcal / target : 0,
                    trained: trained,
                    isSelected: date == selection.dayStart
                ) {
                    withAnimation(.snappy) { selection = date }
                }
                .frame(maxWidth: .infinity)
                .id(date)
            }
        }
        .padding(.horizontal, Space.screen - 6)
    }
}

private struct DayCell: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var scaledRing = 40.0
    var date: Date
    var progress: Double
    var trained: Bool
    var isSelected: Bool
    var action: () -> Void

    private var isFuture: Bool { date > Date.now.dayStart }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Text(date.formatted(.dateTime.weekday(.narrow)))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(date.isToday ? Color.brand : Color.inkTertiary)
                ZStack {
                    if isSelected {
                        Circle().fill(Color.brand)
                    } else {
                        ProgressRing(progress: min(progress, 1), color: .brand, lineWidth: 3)
                    }
                    Text(date.formatted(.dateTime.day()))
                        .font(.metricCaption.weight(.semibold))
                        .foregroundStyle(isSelected ? Color.onBrand : (isFuture ? Color.inkTertiary : Color.ink))
                }
                .frame(width: typeSize.isAccessibilitySize ? scaledRing : 40,
                       height: typeSize.isAccessibilitySize ? scaledRing : 40)
                Circle()
                    .fill(trained ? Color.brand : Color.clear)
                    .frame(width: 5, height: 5)
            }
            .frame(minWidth: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isSelected) { _, selected in selected }
        .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityValue("\(min(1, progress).formatted(.percent)) of calorie target\(trained ? ", trained" : "")")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
