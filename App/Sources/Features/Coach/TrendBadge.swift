import SwiftUI

extension Coach.Trend.State {
    /// The same symbols the weekly notes use, so a stalled lift reads the same in every Coach view.
    var symbol: String {
        switch self {
        case .new: "circle.dashed"
        case .returning: "arrow.counterclockwise"
        case .progressing: "arrow.up.right"
        case .steady: "arrow.right"
        case .possiblyStalled, .plateau: "pause.circle"
        case .dropped: "arrow.down.right"
        }
    }
}

extension Coach.Trend {
    /// Colour goes on the symbol only. The label stays in ink so it is readable in every theme.
    var tint: Color {
        if state == .progressing { return .brand }
        return needsAttention ? .over : .inkSecondary
    }
}

/// A lift's trend: a coloured symbol and the trend in words, on a quiet capsule. Shared by the lifts
/// list and the exercise page so both show the status the same way.
struct TrendBadge: View {
    var trend: Coach.Trend

    var body: some View {
        Label {
            Text(trend.label).foregroundStyle(.ink)
        } icon: {
            Image(systemName: trend.state.symbol).foregroundStyle(trend.tint)
        }
        .font(.label)
        .padding(.horizontal, Space.s)
        .padding(.vertical, Space.xxs)
        .background(trend.state == .progressing ? Color.brandWash : Color.sunken, in: .capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Trend: \(trend.label)")
    }
}
