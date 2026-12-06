import Foundation

nonisolated enum EvidenceGrade: String, Codable, CaseIterable, Identifiable, Sendable {
    case wellSupported = "well-supported"
    case mixed
    case weak
    case preference

    var id: String { rawValue }

    var title: String {
        switch self {
        case .wellSupported: "Well supported"
        case .mixed: "Mixed evidence"
        case .weak: "Weak evidence"
        case .preference: "Personal preference"
        }
    }

    /// One plain sentence for the key at the top of the library.
    var explanation: String {
        switch self {
        case .wellSupported: "Backed by consistent results from good studies or expert consensus."
        case .mixed: "Some good evidence, but results differ or depend on the person."
        case .weak: "Little reliable evidence so far, or the effect looks small."
        case .preference: "A habit some people like; it is not established science."
        }
    }

    var symbol: String {
        switch self {
        case .wellSupported: "checkmark.circle.fill"
        case .mixed: "circle.lefthalf.filled"
        case .weak: "exclamationmark.circle.fill"
        case .preference: "person.circle.fill"
        }
    }
}

nonisolated struct GuidanceInsight: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var topic: String
    var title: String
    var body: String
    var evidence: EvidenceGrade
    var sourceTitle: String
    var sourceURL: String
}

/// The user's own figures that guidance copy may quote.
nonisolated struct GuidanceTargets: Sendable, Equatable {
    var waterMl: Int
    var proteinG: Double
}

extension Profile {
    var guidanceTargets: GuidanceTargets { .init(waterMl: waterTargetMl, proteinG: proteinTarget) }
}

extension GuidanceInsight {
    /// Title and text with `{water}` and `{protein}` filled from the user's own targets, so a note
    /// never quotes a figure that disagrees with Settings.
    func heading(_ targets: GuidanceTargets) -> String { Self.fill(title, targets) }
    func text(_ targets: GuidanceTargets) -> String { Self.fill(body, targets) }

    private static func fill(_ text: String, _ targets: GuidanceTargets) -> String {
        Format.keepingUnitsTogether(
            text.replacingOccurrences(of: "{water}", with: Format.water(ml: targets.waterMl))
                .replacingOccurrences(of: "{protein}", with: "\(Format.grams(targets.proteinG)) g"))
    }
}

/// Carries "open the library at this note" from the Today insight card to the library sheet. The
/// router's `.guidance` sheet has no payload and belongs to the lead, so the card leaves the note's id
/// here and the library takes it when it appears.
enum GuidanceFocus {
    private static var pending: String?

    static func request(_ id: String) { pending = id }

    static func take() -> String? {
        defer { pending = nil }
        return pending
    }
}

nonisolated struct GuidanceProtocol: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var claim: String
    var verdict: EvidenceGrade
    var why: String
    var sourceTitle: String
    var sourceURL: String
}

nonisolated struct GuidanceFile: Codable, Sendable {
    var defaults: TargetDefaults
    var insights: [GuidanceInsight]
    var huberman: [GuidanceProtocol]

    static let empty = GuidanceFile(
        defaults: TargetDefaults(kcal: 2700, proteinG: 160, carbsG: 340, fatG: 80, fibreG: 30, waterMl: 2500, weeklyGymSessions: 3),
        insights: [], huberman: []
    )
}

/// Loads guidance.json once and keeps it for the life of the app.
enum GuidanceStore {
    static let shared: GuidanceFile = load()

    static func load(bundle: Bundle = .main) -> GuidanceFile {
        guard let url = bundle.url(forResource: "guidance", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(GuidanceFile.self, from: data) else { return .empty }
        return normalised(file)
    }

    /// Keeps every figure with its unit in the copy, once, so no line breaks between "400" and "mg".
    static func normalised(_ file: GuidanceFile) -> GuidanceFile {
        var file = file
        let keep = Format.keepingUnitsTogether
        file.insights = file.insights.map { var i = $0; i.title = keep(i.title); i.body = keep(i.body); return i }
        file.huberman = file.huberman.map { var p = $0; p.title = keep(p.title); p.claim = keep(p.claim); p.why = keep(p.why); return p }
        return file
    }

    /// Display names and order for the insight topics.
    static let topicOrder: [(id: String, title: String)] = [
        ("energy", "Energy"), ("protein", "Protein"), ("fats-and-sugars", "Fats and sugars"), ("training", "Training"),
        ("weight", "Body weight"), ("fibre", "Fibre"), ("hydration", "Hydration"),
        ("micronutrients", "Vitamins and minerals"), ("supplements", "Supplements"), ("sleep", "Sleep"),
        ("blood-pressure", "Blood pressure"), ("waist", "Waist and weight"), ("activity", "Activity and steps"),
        ("fibre-and-sugar", "Fibre and sugar"), ("evidence", "Evidence and preference"),
        ("blood-glucose", "Blood glucose"),
    ]

    /// Topics that appear only while the blood glucose log is switched on, so nobody who has not asked
    /// for it meets diabetes guidance on Today or in the library.
    nonisolated static let glucoseTopics: Set<String> = ["blood-glucose"]

    /// The notes to show, without the glucose notes unless the log is on.
    nonisolated static func visible(_ insights: [GuidanceInsight], glucoseEnabled: Bool) -> [GuidanceInsight] {
        glucoseEnabled ? insights : insights.filter { !glucoseTopics.contains($0.topic) }
    }

    static func topicTitle(_ id: String) -> String {
        topicOrder.first { $0.id == id }?.title ?? id.capitalized
    }
}
