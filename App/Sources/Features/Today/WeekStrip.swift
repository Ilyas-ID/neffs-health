import SwiftData
import SwiftUI

/// A swipeable strip of weeks. Each day shows how far through the calorie target it got and
/// whether a training session was logged.
struct WeekStrip: View {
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
        .frame(height: 76)
        .onAppear { visibleWeek = weekStart(of: selection) }
        .onChange(of: selection) { _, newValue in
            let week = weekStart(of: newValue)
            if week != visibleWeek {
                withAnimation(.snappy) { visibleWeek = week }
            }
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
            }
        }
        .padding(.horizontal, Space.screen - 6)
    }
}

private struct DayCell: View {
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
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.onBrand : (isFuture ? Color.inkTertiary : Color.ink))
                }
                .frame(width: 40, height: 40)
                Circle()
                    .fill(trained ? Color.brand : Color.clear)
                    .frame(width: 5, height: 5)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityValue(trained ? "Trained" : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
