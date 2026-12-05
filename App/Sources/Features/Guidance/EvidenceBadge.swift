import SwiftUI

extension EvidenceGrade {
    /// Colour for the symbol only; the label is always written out.
    var tint: Color {
        switch self {
        case .wellSupported: .brand
        case .mixed: .carbs
        case .weak: .over
        case .preference: .inkSecondary
        }
    }
}

/// A small capsule naming how strong the evidence is: a coloured symbol and the grade in words.
struct EvidenceBadge: View {
    var grade: EvidenceGrade

    var body: some View {
        Label {
            Text(grade.title)
                .foregroundStyle(.ink)
        } icon: {
            Image(systemName: grade.symbol)
                .foregroundStyle(grade.tint)
        }
        .font(.footnote.weight(.medium))
        .padding(.horizontal, Space.s)
        .frame(minHeight: 28)
        .background(.sunken, in: .capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Evidence: \(grade.title)")
    }
}
