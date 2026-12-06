import SwiftUI

/// What Neffs Health reads from and saves to Apple Health, and the one button that asks for access.
/// RootView and Settings push it inside their own navigation stacks, so it has none of its own.
///
/// Apple never says whether reading was allowed, so this screen never says "Connected" or "Denied":
/// only when access was requested and where to change it.
struct AppleHealthConnectView: View {
    @Environment(AppleHealthModel.self) private var appleHealth
    @AppStorage(HealthPreferences.Key.glucoseEnabled, store: AppStore.defaults) private var glucoseOn = false
    @AppStorage(HealthPreferences.Key.insulinEnabled, store: AppStore.defaults) private var insulinSwitch = false
    /// Read here rather than through the model so the screen follows the stored date as it changes.
    @AppStorage(HealthPreferences.Key.appleHealthRequestedAt, store: AppStore.defaults) private var requestedAtSeconds: Double?
    @AppStorage(HealthPreferences.Key.appleHealthSavingOff, store: AppStore.defaults) private var savingOff = false
    @ScaledMetric(relativeTo: .body) private var iconColumn = 26.0
    @ScaledMetric(relativeTo: .largeTitle) private var badgeSize = 64.0
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Centred lines are easy to read short, but at accessibility sizes they wrap to a word or two, so
    /// they start at the leading edge instead.
    private var centredAlignment: TextAlignment { typeSize.isAccessibilitySize ? .leading : .center }

    private var insulinOn: Bool { glucoseOn && insulinSwitch }
    private var requestedAt: Date? { requestedAtSeconds.map(Date.init(timeIntervalSince1970:)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                header
                readsCard
                savesCard
                privacyNote
                access
                #if DEBUG
                AppleHealthRoundTripSection()
                #endif
            }
            .screenPadding()
            .padding(.top, Space.xs)
            .padding(.bottom, Space.xl)
            .animation(.smooth, value: requestedAtSeconds)
            .animation(.smooth, value: glucoseOn)
        }
        .screenBackground()
        .navigationTitle("Apple Health")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: glucoseOn) { await appleHealth.checkForNewTypes() }
        .sensoryFeedback(.success, trigger: requestedAtSeconds) { old, new in new != nil && new != old }
    }

    // MARK: - Introduction

    private var header: some View {
        VStack(alignment: typeSize.isAccessibilitySize ? .leading : .center, spacing: Space.m) {
            Image(systemName: "heart")
                .font(.largeTitle)
                .foregroundStyle(.ink)
                .frame(width: badgeSize, height: badgeSize)
                .background(.sunken, in: .rect(cornerRadius: Radius.tile, style: .continuous))
                .accessibilityHidden(true)
            Text("Neffs Health can show what your iPhone and Apple Watch already record, and save what you log here to Apple Health, so your other health apps can use it.")
                .font(.body)
                .foregroundStyle(.inkSecondary)
                .multilineTextAlignment(centredAlignment)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: typeSize.isAccessibilitySize ? .leading : .center)
        .padding(.top, Space.s)
    }

    // MARK: - What is read and saved

    private var readsCard: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeader("Neffs Health reads")
            VStack(alignment: .leading, spacing: Space.s) {
                item("figure.walk", "Steps and active energy")
                item("bed.double", "Sleep")
                item("heart", "Resting heart rate and heart rate variability")
                item("lungs", "Cardio fitness")
                item("heart.text.square", "Blood pressure from monitors and other apps")
                if glucoseOn { item("drop.circle", "Blood glucose from your meter or sensor app") }
                if insulinOn { item("syringe", "Insulin doses from other apps") }
            }
        }
        .card()
    }

    private var savesCard: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeader("Neffs Health saves")
            VStack(alignment: .leading, spacing: Space.s) {
                item("scalemass", "Weight")
                item("fork.knife", "Each day’s food: energy, protein, carbohydrate, fat, fibre and sugar")
                item("drop", "Water")
                item("heart.text.square", "Blood pressure")
                item("ruler", "Waist")
                if glucoseOn { item("drop.circle", "Blood glucose") }
                if insulinOn { item("syringe", "Insulin doses") }
            }
            Text("Only what you type in. Edits and deletions from the last 30 days reach Apple Health too. Workouts aren’t saved, so a session your Apple Watch recorded is never counted twice.")
                .font(.footnote)
                .foregroundStyle(.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if savingOff {
                Text("Saving is switched off. Turn on Save to Apple Health in Settings > Health to start again.")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card()
    }

    private func item(_ symbol: String, _ title: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: symbol)
                .foregroundStyle(.inkSecondary)
                .frame(width: iconColumn)
                .accessibilityHidden(true)
            Text(title)
                .font(.body)
                .foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var privacyNote: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: "lock")
                .foregroundStyle(.inkSecondary)
                .frame(width: iconColumn)
                .accessibilityHidden(true)
            Text("What comes from Apple Health stays on your iPhone. Neffs Health reads it fresh each time, keeps no copy, and never sends it to AI services.")
                .font(.subheadline)
                .foregroundStyle(.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Space.l)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Access

    @ViewBuilder
    private var access: some View {
        if !appleHealth.isAvailable {
            Label {
                Text("Apple Health isn’t available on this device.")
                    .font(.body)
                    .foregroundStyle(.ink)
            } icon: {
                Image(systemName: "heart.slash").foregroundStyle(.inkSecondary)
            }
            .card()
        } else if let requestedAt {
            requested(on: requestedAt)
        } else {
            VStack(spacing: Space.s) {
                if appleHealth.requestFailed { failureNote }
                Button("Connect Apple Health", action: requestAccess)
                    .buttonStyle(.primary)
                    .disabled(appleHealth.isRequesting)
                Text("Apple lists each type on the next screen. You choose what to allow, and can change it at any time.")
                    .font(.footnote)
                    .foregroundStyle(.inkSecondary)
                    .multilineTextAlignment(centredAlignment)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: typeSize.isAccessibilitySize ? .leading : .center)
                    .padding(.horizontal, typeSize.isAccessibilitySize ? 0 : Space.m)
            }
        }
    }

    private func requested(on date: Date) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Access requested on \(Self.requestDate(date)).")
                    .font(.headline)
                    .foregroundStyle(.ink)
                Text("To change what Neffs Health can read or save, open Settings > Privacy & Security > Health > Neffs Health, or the Health app.")
                    .font(.subheadline)
                    .foregroundStyle(.inkSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)

            if appleHealth.hasTypesToAsk {
                note("plus.circle", "There’s something new to ask about since then, such as blood glucose. Review access to choose.")
            } else if appleHealth.lastRequestAskedNothing {
                note("checkmark.circle", "Apple Health already has your answer for every type, so there was nothing new to ask.")
            }
            if appleHealth.requestFailed { failureNote }

            if appleHealth.hasTypesToAsk {
                reviewButton.buttonStyle(.primary)
            } else {
                reviewButton.buttonStyle(.secondary)
            }
        }
        .card()
    }

    private var reviewButton: some View {
        Button("Review access", action: requestAccess)
            .disabled(appleHealth.isRequesting)
    }

    private var failureNote: some View {
        note("exclamationmark.circle", "Apple Health couldn’t show its permission screen. Try again in a moment.")
    }

    private func note(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.inkSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func requestAccess() {
        Task { await appleHealth.requestAccess() }
    }

    /// "5 December", with the year only outside the current one.
    static func requestDate(_ date: Date) -> String {
        let style: Date.FormatStyle = .dateTime.day().month(.wide)
        let sameYear = Calendar.current.isDate(date, equalTo: .now, toGranularity: .year)
        return date.formatted(sameYear ? style : style.year())
    }
}

#if DEBUG
/// Debug builds only: how many objects from Neffs Health Apple Health holds, per type, and what the last
/// sync did. For the round trip each category must pass before release: create, edit, then delete one
/// reading, counting after each step (1, 1, 0). Blood pressure shows its correlation and both member
/// types, so a member left behind by a delete shows up.
private struct AppleHealthRoundTripSection: View {
    @Environment(AppleHealthModel.self) private var appleHealth
    @State private var counts: [AppleHealthSavedCount] = []
    @State private var countedAt: Date?
    @State private var report: AppleHealthSyncReport?
    @State private var isWorking = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeader("Saved in Apple Health", subtitle: "Debug builds only. Objects from Neffs Health, per type, for round-trip checks.")

            if counts.isEmpty {
                Text(isWorking ? "Counting…" : "Not counted yet.")
                    .font(.subheadline)
                    .foregroundStyle(.inkSecondary)
            } else {
                Grid(alignment: .leading, horizontalSpacing: Space.m, verticalSpacing: Space.xs) {
                    ForEach(counts) { count in
                        GridRow {
                            Text(count.title)
                                .foregroundStyle(.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(count.count.map { String($0) } ?? "–")
                                .font(.metricSmall)
                                .monospacedDigit()
                                .foregroundStyle(.ink)
                                .contentTransition(.numericText())
                                .gridColumnAlignment(.trailing)
                        }
                        if let latest = count.latest, count.failure == nil {
                            GridRow {
                                Text("Newest: \(latest)")
                                    .font(.caption)
                                    .foregroundStyle(.inkSecondary)
                                    .gridCellColumns(2)
                            }
                        }
                        if let failure = count.failure {
                            GridRow {
                                Text(failure)
                                    .font(.caption)
                                    .foregroundStyle(.inkSecondary)
                                    .gridCellColumns(2)
                            }
                        }
                    }
                }
                .font(.body)
                if let countedAt {
                    Text("Counted at \(countedAt.formatted(date: .omitted, time: .standard)).")
                        .font(.caption)
                        .foregroundStyle(.inkSecondary)
                }
            }

            ViewThatFits {
                HStack(spacing: Space.l) { actions }
                VStack(alignment: .leading, spacing: Space.s) { actions }
            }
            .font(.subheadline.weight(.medium))
            .disabled(isWorking)

            if let report { Self.reportLines(report) }
        }
        .card()
        .task {
            report = appleHealth.lastSyncReport
            if appleHealth.hasRequestedAccess { await count() }
        }
    }

    @ViewBuilder
    private var actions: some View {
        Button(counts.isEmpty ? "Count" : "Count again") { Task { await count() } }
            .frame(minHeight: 44)
        Button("Sync now") {
            Task {
                isWorking = true
                await appleHealth.syncNow()
                report = appleHealth.lastSyncReport
                await count()
            }
        }
        .frame(minHeight: 44)
    }

    private func count() async {
        isWorking = true
        defer { isWorking = false }
        let result = await appleHealth.savedCounts()
        withAnimation(.smooth) {
            counts = result
            countedAt = .now
        }
    }

    private static func reportLines(_ report: AppleHealthSyncReport) -> some View {
        let tally: ([AppleHealthRecordKind: Int]) -> String = { counts in
            counts.isEmpty ? "none" : counts.sorted { $0.key < $1.key }.map { "\($0.key.title) \($0.value)" }.joined(separator: ", ")
        }
        return VStack(alignment: .leading, spacing: Space.xxs) {
            Text("Last sync at \(report.finishedAt.formatted(date: .omitted, time: .standard))")
                .font(.subheadline.weight(.medium))
            if let blocked = report.blocked {
                Text("Didn’t run: \(blocked.explanation)")
            } else {
                Text("Written: \(tally(report.written))")
                Text("Deleted: \(tally(report.deleted))")
                ForEach(report.skipped.keys.sorted(), id: \.self) { kind in
                    Text("Skipped \(kind.title): \(report.skipped[kind] ?? "")")
                }
                ForEach(report.problems, id: \.self) { Text($0) }
            }
        }
        .font(.caption)
        .foregroundStyle(.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}
#endif
