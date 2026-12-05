import SwiftUI

/// A circular progress ring. Past 100% the ring keeps going with a second lap drawn on top, so being
/// over a target is visible rather than clamped away.
struct ProgressRing: View {
    var progress: Double
    var color: Color = .brand
    var lineWidth: CGFloat = 12
    /// Colour of the second lap once progress passes 1.
    var overColor: Color? = nil

    private var clamped: Double { max(0, progress.isFinite ? progress : 0) }

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.16), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(clamped, 1))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if clamped > 1 {
                Circle()
                    .trim(from: 0, to: min(clamped - 1, 1))
                    .stroke(overColor ?? color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: .black.opacity(0.25), radius: lineWidth / 4)
            }
        }
        .padding(lineWidth / 2)
        .animation(.smooth(duration: 0.7), value: clamped)
        .accessibilityElement()
        .accessibilityValue(Text(clamped, format: .percent.precision(.fractionLength(0))))
    }
}

/// A slim horizontal progress bar with a rounded track.
struct ProgressBar: View {
    var progress: Double
    var color: Color = .brand
    var height: CGFloat = 6

    private var clamped: Double { max(0, progress.isFinite ? progress : 0) }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.16))
                Capsule()
                    .fill(color)
                    .frame(width: max(height, proxy.size.width * min(clamped, 1)))
                    .opacity(clamped > 0 ? 1 : 0)
            }
        }
        .frame(height: height)
        .animation(.smooth(duration: 0.6), value: clamped)
        .accessibilityElement()
        .accessibilityValue(Text(clamped, format: .percent.precision(.fractionLength(0))))
    }
}
