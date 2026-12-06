import SwiftData
import SwiftUI

/// The lab results card: the latest HbA1c in mmol/mol and per cent, its date, and the NHS band as
/// sourced information about the number, never about the person.
struct LabResultsCard: View {
    /// Every lab result, oldest first.
    let results: [LabResult]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeader("Lab results")
            if let latest = results.last {
                LabResultHeadline(result: latest)
                LabResultNote(value: latest.value)
                if results.count >= 2 {
                    let previous = results[results.count - 2]
                    Text("Previous result: \(Format.hba1c(previous.value)) on \(Format.shortDate(previous.takenAt)).")
                        .font(.footnote).foregroundStyle(.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ProgressRule()
            HealthSeeAllLink(title: "All results", destination: .labResults)
        }
        .healthCard()
    }
}

private struct LabResultHeadline: View {
    let result: LabResult

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(result.kind.title)
                .font(.subheadline.weight(.medium)).foregroundStyle(.inkSecondary)
            HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                Text("\(Int(result.value.rounded()))").font(.metricLarge).foregroundStyle(.ink)
                    .contentTransition(.numericText())
                Text(result.kind.unit).font(.subheadline).foregroundStyle(.inkSecondary)
            }
            Text("\(Format.hba1cPercent(result.value)) · Test on \(Format.longDate(result.takenAt))")
                .font(.footnote).foregroundStyle(.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Latest \(result.kind.title)")
        .accessibilityValue("\(Int(result.value.rounded())) millimoles per mole, \(Format.hba1cPercent(result.value)). Test on \(Format.longDate(result.takenAt))")
    }
}

/// The NHS band line, in a quiet box, with its source.
private struct LabResultNote: View {
    let value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(HealthSummary.hba1cNote(value))
                .font(.subheadline).foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text("Source: NHS")
                .font(.caption).foregroundStyle(.inkSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.m)
        .background(.sunken, in: .rect(cornerRadius: Radius.small))
        .accessibilityElement(children: .combine)
    }
}

// MARK: Detail

/// Every lab result, newest first, with the NHS HbA1c ranges as information.
struct LabResultsDetailRows: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Query(sort: \LabResult.takenAt, order: .reverse) private var results: [LabResult]

    var body: some View {
        if let latest = results.first {
            VStack(alignment: .leading, spacing: Space.m) {
                LabResultHeadline(result: latest)
                LabResultNote(value: latest.value)
            }
            .healthCard()
            .progressRow()
        }

        if !results.isEmpty {
            HealthListHeader(title: "Results").progressRow()
            ForEach(Array(results.enumerated()), id: \.element.id) { index, result in
                HealthEditableRow(
                    title: "\(result.kind.title) \(Format.hba1c(result.value))",
                    detail: healthDetailLine([Format.hba1cPercent(result.value), Format.longDate(result.takenAt), result.note]),
                    noun: "result",
                    summary: "The \(Format.hba1c(result.value)) result from \(Format.shortDate(result.takenAt))",
                    edit: { router.present(.labResult(editing: result)) },
                    delete: {
                        context.delete(result)
                        context.saveQuietly()
                        Haptics.success()
                    })
                .healthCardRow(.of(index, in: results.count))
            }
        }

        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("About HbA1c")
            Text("HbA1c is a blood test that reflects your average blood sugar over recent months. It is measured by a blood test arranged by your GP or clinic. The NHS uses these ranges:")
                .font(.subheadline).foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: Space.s) {
                HealthBandRow(title: "Below the prediabetes range", detail: "Below \(Format.hba1c(HealthReference.hba1cRaisedFrom))")
                HealthBandRow(title: "Prediabetes", detail: "42 to \(Format.hba1c(HealthReference.hba1cDiabetesFrom - 1))")
                HealthBandRow(title: "Diabetes range", detail: "\(Format.hba1c(HealthReference.hba1cDiabetesFrom)) or more")
            }
            Text("Your GP or diabetes team can explain what a result means for you. Source: NHS.")
                .font(.footnote).foregroundStyle(.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .healthCard()
        .progressRow()

        HealthFooter().progressRow()
    }
}
