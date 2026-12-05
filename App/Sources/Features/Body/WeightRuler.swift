import SwiftUI

struct WeightRuler: View {
    @Binding var kg: Double
    let scale: WeightScale
    @State private var dragOrigin: Double?
    @State private var remainder: CGFloat = 0
    @ScaledMetric(relativeTo: .caption) private var tickSpacing: CGFloat = 10
    @ScaledMetric(relativeTo: .caption) private var rulerHeight: CGFloat = 54

    var body: some View {
        Canvas { context, size in
            let centre = size.width / 2
            let index = Int((scale.value(kg: kg) / scale.tick).rounded())
            // A typed value can sit between ticks. Shifting the ticks keeps the cursor on the value itself.
            let shift = CGFloat(scale.tickFraction(kg: kg)) * tickSpacing
            let visibleTicks = Int(ceil(centre / tickSpacing)) + 1
            for offset in -visibleTicks...visibleTicks {
                let tick = index + offset
                guard tick > 0 else { continue }
                let major = tick.isMultiple(of: 10)
                let x = centre + CGFloat(offset) * tickSpacing - shift + remainder
                let height: CGFloat = major ? 23 : tick.isMultiple(of: 5) ? 17 : 10
                var path = Path()
                path.move(to: CGPoint(x: x, y: 4))
                path.addLine(to: CGPoint(x: x, y: 4 + height))
                context.stroke(path, with: .color(major ? .inkSecondary : .inkTertiary), lineWidth: 1)
                if major {
                    let label = Text(Format.kg(Double(tick) * scale.tick))
                        .font(.caption).foregroundStyle(.inkSecondary)
                    context.draw(label, at: CGPoint(x: x, y: 27 + Space.xxs), anchor: .top)
                }
            }
            let cursor = CGRect(x: centre - 1.5, y: 0, width: 3, height: 29)
            context.fill(Path(roundedRect: cursor, cornerRadius: 1.5), with: .color(.brand))
        }
        .frame(height: rulerHeight)
        // Labels are centred on their ticks, so one near an edge always overhangs. Fading the ends lets it
        // dissolve instead of being sliced to a wrong-looking number. Only the mask's alpha is used.
        .mask {
            LinearGradient(stops: [
                .init(color: .ink.opacity(0), location: 0),
                .init(color: .ink, location: 0.12),
                .init(color: .ink, location: 0.88),
                .init(color: .ink.opacity(0), location: 1)
            ], startPoint: .leading, endPoint: .trailing)
        }
        .contentShape(.rect)
        .gesture(DragGesture(minimumDistance: 2).onChanged { gesture in
            let start = dragOrigin ?? kg
            dragOrigin = start
            let movement = gesture.translation.width / tickSpacing
            let steps = Int(movement.rounded())
            let next = scale.stepped(kg: start, ticks: -steps)
            remainder = (movement - CGFloat(steps)) * tickSpacing
            if next != kg { kg = next }
        }.onEnded { _ in
            dragOrigin = nil
            remainder = 0
        })
        .sensoryFeedback(.selection, trigger: kg)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Weight ruler")
        .accessibilityValue(Format.bodyWeight(kg: kg, unit: scale.unit == .stone ? .lb : scale.unit))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: kg = scale.stepped(kg: kg, ticks: 1)
            case .decrement: kg = scale.stepped(kg: kg, ticks: -1)
            @unknown default: break
            }
        }
    }
}
