import SwiftUI

/// Settings › Appearance: the colour theme, the typeface and the Today layout.
///
/// The previews are drawn from each option's own values, so they are accurate before anything is
/// applied. The pick is saved at once for the next launch and for widgets, and applied across the app when Settings closes.
struct AppearanceSettingsView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.colorScheme) private var scheme

    @Environment(\.dynamicTypeSize) private var typeSize

    // Picks wait on the router until Settings closes. Writing the live store now would redraw only the
    // views that happen to refresh, leaving the screen half in the old style and half in the new.
    private var theme: AppTheme { router.pendingTheme ?? AppearanceStore.theme }
    private var typeface: AppTypeface { router.pendingTypeface ?? AppearanceStore.typeface }
    @AppStorage("todayLayout", store: AppStore.defaults) private var layout = TodayLayout.classic

    /// One column at accessibility sizes, so names and summaries are never squeezed or cut.
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: Space.s), count: typeSize.isAccessibilitySize ? 1 : 2)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                section("Theme") {
                    LazyVGrid(columns: columns, spacing: Space.s) {
                        ForEach(AppTheme.allCases) { option in
                            Button {
                                router.pendingTheme = option == AppearanceStore.theme ? nil : option
                                AppearanceStore.save(option)
                                Haptics.tap()
                            } label: {
                                ThemeSwatch(theme: option, isSelected: option == theme, dark: scheme == .dark)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(option.title), \(option.summary(dark: scheme == .dark))")
                            .accessibilityAddTraits(option == theme ? .isSelected : [])
                        }
                    }
                }

                section("Typeface") {
                    VStack(spacing: 0) {
                        ForEach(AppTypeface.allCases) { option in
                            choiceRow(isSelected: option == typeface, isLast: option == AppTypeface.allCases.last) {
                                router.pendingTypeface = option == AppearanceStore.typeface ? nil : option
                                AppearanceStore.save(option)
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
    @Environment(\.dynamicTypeSize) private var typeSize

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

            HStack(alignment: .top, spacing: Space.xs) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(theme.title).font(.subheadline.weight(.semibold)).foregroundStyle(color(t.ink))
                    if typeSize.isAccessibilitySize {
                        summary(t).fixedSize(horizontal: false, vertical: true)
                    } else {
                        // Reserved space keeps the two-column cards the same height.
                        summary(t).lineLimit(2, reservesSpace: true)
                    }
                }
                Spacer(minLength: 0)
                if isSelected && typeSize.isAccessibilitySize { checkmark(t) }
            }
        }
        .padding(Space.s)
        .background(color(t.canvas), in: .rect(cornerRadius: Radius.tile))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.tile)
                .strokeBorder(isSelected ? color(t.brand) : Color.hairline, lineWidth: isSelected ? 2.5 : 1)
        }
        .overlay(alignment: .topTrailing) {
            // At accessibility sizes the tick moves beside the name, where it cannot cover the preview.
            if isSelected && !typeSize.isAccessibilitySize { checkmark(t).padding(Space.xs) }
        }
    }

    private func summary(_ t: ThemeTokens) -> some View {
        Text(theme.summary(dark: dark)).font(.caption).foregroundStyle(color(t.inkSecondary))
    }

    private func checkmark(_ t: ThemeTokens) -> some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.title3)
            .foregroundStyle(color(t.onBrand), color(t.brand))
    }
}

nonisolated extension AppTheme {
    /// One line on the theme's look. It names colours, so it follows the appearance the swatch is drawn
    /// in: "Warm paper" would contradict a dark preview.
    func summary(dark: Bool) -> String {
        switch (self, dark) {
        case (.evergreen, false): "Warm paper and deep green"
        case (.evergreen, true): "Charcoal and soft mint green"
        case (.graphite, _): "Neutral greys, black and white"
        case (.cobalt, false): "Cool white and strong blue"
        case (.cobalt, true): "Midnight navy and bright blue"
        case (.clay, false): "Cream and terracotta"
        case (.clay, true): "Espresso and soft terracotta"
        case (.plum, false): "Soft lilac and aubergine"
        case (.plum, true): "Deep aubergine and soft lilac"
        case (.volt, false): "Off-white with an olive accent"
        case (.volt, true): "Near black with a lime accent"
        }
    }
}
