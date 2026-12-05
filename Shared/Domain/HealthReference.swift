import Foundation

/// Published figures the Health area quotes, with the population each applies to. Four kinds of
/// number live here and must never be mixed: lab thresholds (only next to a lab result the user typed),
/// type 1 targets (information text only), sensor consensus figures (only on dense sensor data), and
/// general guidance. Glucose is in mmol/L and is rounded to 0.1 before any comparison.
nonisolated enum HealthReference {
    // MARK: Blood glucose (people with diabetes)

    /// NHS and Diabetes UK: a hypo is "usually below 4". Used only to offer the NHS page on low blood sugar.
    static let hypoBelow = 4.0

    /// International Consensus on Time in Range (Battelino et al., Diabetes Care 2019), adults with
    /// type 1 or type 2 diabetes using a sensor. Only applied to qualifying Apple Health sensor data.
    static let sensorRangeLow = 3.9
    static let sensorRangeHigh = 10.0
    static let sensorVeryLowBelow = 3.0
    static let sensorVeryHighAbove = 13.9
    static let timeInRangeTargetPercent = 70.0
    static let timeBelowTargetPercent = 4.0
    static let timeVeryLowTargetPercent = 1.0
    static let timeAboveTargetPercent = 25.0
    static let timeVeryHighTargetPercent = 5.0
    /// The consensus needs 14 days of data with at least 70% of it present.
    static let sensorMinimumDays = 14
    static let sensorMinimumCoverage = 0.70
    /// Coverage is counted in 15-minute slots.
    static let sensorSlotMinutes = 15

    /// NICE NG17, adults with type 1 diabetes. Information text only, never a default band.
    static let type1WakingRange = 5.0...7.0
    static let type1BeforeMealsRange = 4.0...7.0
    static let type1AfterMealsRange = 5.0...9.0
    static let type1AfterMealsMinimumMinutes = 90

    /// Plausible meter readings. Outside this the entry sheet asks the user to check the number.
    static let glucoseEntryRange = 1.0...35.0

    // MARK: HbA1c (lab results only, mmol/mol, NHS)

    static let hba1cRaisedFrom = 42.0
    static let hba1cDiabetesFrom = 48.0
    static let hba1cEntryRange = 15.0...200.0

    static func hba1cPercent(fromMmolPerMol value: Double) -> Double { 0.09148 * value + 2.152 }
    static func hba1cMmolPerMol(fromPercent value: Double) -> Double { (value - 2.152) / 0.09148 }

    // MARK: Blood pressure (mmHg, NICE NG136 and NHS)

    /// Home readings at or above 135/85 are high; either number counts.
    static let homeHighSystolic = 135
    static let homeHighDiastolic = 85
    /// The NHS describes readings below 90/60 as low.
    static let lowSystolicBelow = 90
    static let lowDiastolicBelow = 60
    /// A 7-day average is shown once readings exist on at least 4 of the last 7 days.
    static let averageWindowDays = 7
    static let averageMinimumDays = 4
    static let systolicEntryRange = 60...260
    static let diastolicEntryRange = 30...160
    static let pulseEntryRange = 30...220

    // MARK: Waist (NICE NG246, 2025)

    static let waistToHeightIncreasedFrom = 0.50
    static let waistToHeightHighFrom = 0.60
    /// Waist-to-height bands are not meant for a BMI of 35 or more.
    static let waistToHeightValidBelowBMI = 35.0
    static let waistEntryRange = 40.0...200.0

    // MARK: Insulin

    static let insulinEntryRange = 0.5...100.0
    static let insulinStep = 0.5

    // MARK: General guidance

    /// NHS: most adults need 7 to 9 hours.
    static let sleepHoursRange = 7.0...9.0
    /// Paluch et al., Lancet Public Health 2022: the benefit levels off around here for adults under 60.
    static let stepsLevelOff = 8_000...10_000
    /// UK Chief Medical Officers: 150 minutes of moderate activity and 2 strength days a week.
    static let moderateMinutesPerWeek = 150
    static let strengthDaysPerWeek = 2
    /// NHS and SACN.
    static let fibreGramsPerDay = 30.0
    static let freeSugarsMaxGramsPerDay = 30.0

    /// "Your usual range" for an Apple Health measure needs this many days of data.
    static let usualRangeMinimumDays = 14
    static let usualRangeWindowDays = 30
}
