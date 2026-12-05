import SwiftUI
import WidgetKit

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    let entry: TodayWidgetEntry

    var body: some View {
        switch family {
        case .accessoryInline:
            let note = switch entry.energy.status {
            case .left: ""
            case .over: " over"
            case .onTarget: " on target"
            }
            Text("\(entry.kcalAmount) kcal\(note) · \(entry.proteinAmount) g protein left")
                .privacySensitive()
        case .accessoryCircular:
            Gauge(value: min(1, max(0, entry.energyFraction))) {
                Text(entry.kcalLabel).font(.caption2)
            } currentValueLabel: {
                Text(entry.kcalAmount)
                    .font(.metricSmall)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .contentTransition(.numericText())
            }
            .gaugeStyle(.accessoryCircular)
            .widgetAccentable()
            .accessibilityLabel("Energy")
            .accessibilityValue("\(entry.kcalAmount) \(entry.kcalLabel)")
            .privacySensitive()
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("\(entry.kcalAmount) \(entry.kcalLabel)")
                    .font(.metricSmall)
                    .widgetAccentable()
                Text("\(entry.proteinAmount) g protein to go")
                    .font(.label)
                ProgressBar(progress: entry.energy.ringProgress, color: .primary, height: 3)
                    .accessibilityHidden(true)
            }
            .contentTransition(.numericText())
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .accessibilityElement(children: .combine)
            .privacySensitive()
        case .systemMedium:
            GeometryReader { size in
                HStack(spacing: Space.m) {
                    ring
                        .frame(width: min(size.size.height, size.size.width * 0.39))
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach([Macro.protein, .carbs, .fat]) { macro in
                            macroRow(macro)
                                .frame(maxHeight: .infinity)
                        }
                        GymCheckInButton(state: entry.gym)
                    }
                }
            }
        default:
            VStack(spacing: Space.xxs) {
                ring
                Text("\(entry.proteinAmount) g protein left")
                    .font(.metricCaption)
                    .foregroundStyle(mode == .fullColor ? Color.inkSecondary : .primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
                    .privacySensitive()
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var ring: some View {
        ProgressRing(progress: entry.energy.ringProgress, lineWidth: 8, overColor: .over)
            .widgetAccentable()
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                VStack(spacing: 0) {
                    Text(entry.kcalAmount)
                        .font(.metric)
                        .foregroundStyle(mode == .fullColor ? (entry.energy.status == .over ? Color.over : .ink) : .primary)
                        .contentTransition(.numericText())
                    Text(entry.kcalLabel)
                        .font(.caption)
                        .foregroundStyle(mode == .fullColor ? Color.inkSecondary : .secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(Space.s)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Energy")
            .accessibilityValue(entry.energy.spokenValue)
            .privacySensitive()
    }

    private func macroRow(_ macro: Macro) -> some View {
        let eaten = macro.value(in: entry.eaten)
        let target = macro.value(in: entry.targets)
        let left = Format.grams(entry.gramsLeft(macro))
        return VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                Text(macro.title)
                    .font(.label)
                    .foregroundStyle(mode == .fullColor ? Color.inkSecondary : .secondary)
                Spacer(minLength: 0)
                Text("\(left) g left")
                    .font(.metricCaption)
                    .foregroundStyle(mode == .fullColor ? Color.ink : .primary)
                    .contentTransition(.numericText())
            }
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            ProgressBar(progress: target > 0 ? eaten / target : 0, color: macro.color, height: 3)
                .widgetAccentable()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(macro.title)
        .accessibilityValue("\(left) grams left, \(Format.grams(eaten)) of \(Format.grams(target)) grams eaten")
        .privacySensitive()
    }
}
