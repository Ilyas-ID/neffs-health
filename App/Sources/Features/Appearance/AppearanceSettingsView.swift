import SwiftUI

/// Settings › Appearance: the colour theme, the typeface and the Today layout.
///
/// The previews are drawn from each option's own values, so they are accurate before anything is
/// applied. The choice is saved at once and the rest of the app is redrawn when Settings closes.
struct AppearanceSettingsView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.colorScheme) private var scheme

    @State private var theme = AppearanceStore.theme
    @State private var typeface = AppearanceStore.typeface
    @AppStorage("todayLayout", store: AppStore.defaults) private var layout = TodayLayout.classic

    private let columns = [GridItem(.flexible(), spacing: Space.s), GridItem(.flexible(), spacing: Space.s)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                section("Theme") {
                    LazyVGrid(columns: columns, spacing: Space.s) {
                        ForEach(AppTheme.allCases) { option in
                            Button {
                                theme = option
                                AppearanceStore.theme = option
                                router.appearanceChanged = true
                                Haptics.tap()
                            } label: {
                                ThemeSwatch(theme: option, isSelected: option == theme, dark: scheme == .dark)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(option.title), \(option.summary)")
                            .accessibilityAddTraits(option == theme ? .isSelected : [])
                        }
                    }
                }

                section("Typeface") {
                    VStack(spacing: 0) {
                        ForEach(AppTypeface.allCases) { option in
                            choiceRow(isSelected: option == typeface, isLast: option == AppTypeface.allCases.last) {
                                typeface = option
                                AppearanceStore.typeface = option
                                router.appearanceChanged = true
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(option.title)
                                        .font(option.font(.body, weight: .semibold))
                                        .foregroundStyle(.ink)
                                    Text("1,234 kcal and 77 g of protein to go")
                                        .font(option.font(.subheadline))
                                        .foregroundStyle(.inkSecondary)
                                }
                            }
                        }
                    }
                    .card(padding: 0)
                }

                section("Today layout") {
                    VStack(spacing: 0) {
                        ForEach(TodayLayout.allCases) { option in
                            choiceRow(isSelected: option == layout, isLast: option == TodayLayout.allCases.last) {
                                layout = option
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(option.title).font(.body.weight(.semibold)).foregroundStyle(.ink)
                                    Text(option.summary).font(.subheadline).foregroundStyle(.inkSecondary)
                                }
                            }
                        }
                    }
                    .card(padding: 0)
                }

                Text("Theme and typeface are applied across the app when you close Settings.")
                    .font(.footnote)
                    .foregroundStyle(.inkSecondary)
            }
            .screenPadding()
            .padding(.vertical, Space.m)
        }
        .screenBackground()
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(title).font(.sectionTitle).foregroundStyle(.ink)
            content()
        }
    }

    private func choiceRow(isSelected: Bool, isLast: Bool, action: @escaping () -> Void,
                           @ViewBuilder label: () -> some View) -> some View {
        Button {
            action()
            Haptics.tap()
        } label: {
            VStack(spacing: 0) {
                HStack(spacing: Space.s) {
                    label()
                    Spacer(minLength: Space.s)
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.brand)
                        .opacity(isSelected ? 1 : 0)
                }
                .padding(.horizontal, Space.l)
                .padding(.vertical, Space.s)
                .frame(minHeight: 56)
                if !isLast {
                    Rectangle().fill(.hairline).frame(height: 1).padding(.leading, Space.l)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A small picture of a theme: its page, a card, the calorie ring and the macro bars.
private struct ThemeSwatch: View {
    let theme: AppTheme
    let isSelected: Bool
    let dark: Bool

    private func color(_ tone: Tone) -> Color { Color(uiColor: UIColor(hex: dark ? tone.dark : tone.light)) }

    var body: some View {
        let t = theme.tokens
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                ZStack {
                    Circle().stroke(color(t.sunken), lineWidth: 6)
                    Circle().trim(from: 0, to: 0.62)
                        .stroke(color(t.brand), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 40, height: 40)
                VStack(spacing: 6) {
                    ForEach([(t.protein, 0.7), (t.carbs, 0.5), (t.fat, 0.6)], id: \.1) { tone, fill in
                        GeometryReader { proxy in
                            Capsule().fill(color(t.sunken))
                            Capsule().fill(color(tone)).frame(width: proxy.size.width * fill)
                        }
                        .frame(height: 5)
                    }
                }
            }
            .padding(Space.s)
            .background(color(t.surface), in: .rect(cornerRadius: Radius.small))

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(theme.title).font(.subheadline.weight(.semibold)).foregroundStyle(color(t.ink))
                    Text(theme.summary).font(.caption).foregroundStyle(color(t.inkSecondary))
                        .lineLimit(2, reservesSpace: true)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(Space.s)
        .background(color(t.canvas), in: .rect(cornerRadius: Radius.tile))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.tile)
                .strokeBorder(isSelected ? color(t.brand) : Color.hairline, lineWidth: isSelected ? 2.5 : 1)
        }
        .overlay(alignment: .topTrailing) {
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(color(t.onBrand), color(t.brand))
                    .padding(8)
            }
        }
    }
}
