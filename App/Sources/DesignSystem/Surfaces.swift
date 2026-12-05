import SwiftUI

extension View {
    /// Places content on a raised card: surface colour, generous radius, hairline edge.
    func card(padding: CGFloat = Space.l, radius: CGFloat = Radius.card) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.surface, in: .rect(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(.hairline, lineWidth: 1)
            }
    }

    /// The standard page treatment for a scrolling screen: canvas background and screen insets.
    func screenBackground() -> some View {
        self.background(Color.canvas.ignoresSafeArea())
    }

    /// Standard horizontal inset for content inside a scroll view.
    func screenPadding() -> some View {
        self.padding(.horizontal, Space.screen)
    }
}

/// A titled group of content with an optional trailing action, used to break a screen into sections.
struct SectionHeader<Trailing: View>: View {
    var title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    init(_ title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.sectionTitle)
                    .foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: Space.s)
            trailing
                .font(.subheadline.weight(.medium))
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A selectable capsule used for filters and short choices.
struct Chip: View {
    var title: String
    var symbol: String?
    var isSelected: Bool
    var action: () -> Void

    init(_ title: String, symbol: String? = nil, isSelected: Bool, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.isSelected = isSelected
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).imageScale(.small) }
                Text(title)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .foregroundStyle(isSelected ? Color.onBrand : Color.ink)
            .background(isSelected ? Color.brand : Color.surface, in: .capsule)
            .overlay { Capsule().strokeBorder(.hairline, lineWidth: isSelected ? 0 : 1) }
            // The capsule stays 36 pt so chips read light; the clear band above and below brings the
            // touch area to 44 pt. It is part of the layout, not only contentShape, so it still works
            // inside the horizontal scroll views that hold most chip rows.
            .padding(.vertical, Space.xxs)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: isSelected)
    }
}

/// The main call-to-action: a full-width capsule in the brand colour.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(.onBrand)
            .background(.brand.opacity(isEnabled ? 1 : 0.35), in: .capsule)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}

/// A quieter full-width capsule for the secondary action beside a primary one.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(.ink)
            .background(.sunken, in: .capsule)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var secondary: SecondaryButtonStyle { SecondaryButtonStyle() }
}

/// A round icon button for compact actions inside cards (add, tick, more).
struct CircleIconButton: View {
    var symbol: String
    var label: String
    var isFilled: Bool = false
    var size: CGFloat = 44
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: size, height: size)
                .foregroundStyle(isFilled ? Color.onBrand : Color.brand)
                .background(isFilled ? Color.brand : Color.brandWash, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
