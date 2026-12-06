import Foundation
import SwiftData

/// Reads the database into an `ExportDocument`, and writes it to a temporary file for sharing.
enum ExportBuilder {
    static func build(from context: ModelContext, now: Date = .now) -> ExportDocument {
        let profile = context.profile()
        let weights = context.weightEntries().map {
            ExportDocument.WeightRecord(day: $0.day, kg: $0.kg, loggedAt: $0.loggedAt, note: $0.note)
        }

        let logs = ((try? context.fetch(FetchDescriptor<FoodLog>(sortBy: [SortDescriptor(\.day), SortDescriptor(\.loggedAt)]))) ?? [])
            .map { log in
                ExportDocument.FoodLogRecord(
                    id: log.id, day: log.day, loggedAt: log.loggedAt, slot: log.slotRaw, title: log.title,
                    servings: log.servings, source: log.sourceRaw, note: log.note, mealSlug: log.meal?.slug,
                    nutrition: .init(log.nutrition),
                    items: log.sortedItems.map {
                        .init(name: $0.name, grams: $0.grams, foodSlug: $0.food?.slug, nutrition: .init($0.nutrition))
                    }
                )
            }

        let planned = ((try? context.fetch(FetchDescriptor<PlannedMeal>(sortBy: [SortDescriptor(\.day), SortDescriptor(\.order)]))) ?? [])
            .map {
                ExportDocument.PlannedMealRecord(day: $0.day, slot: $0.slotRaw, mealSlug: $0.meal?.slug,
                                                 servings: $0.servings, eaten: $0.isEaten)
            }

        let foods = ((try? context.fetch(FetchDescriptor<Food>(predicate: #Predicate { $0.isCustom }, sortBy: [SortDescriptor(\.name)]))) ?? [])
            .map {
                ExportDocument.FoodRecord(slug: $0.slug, name: $0.name, detail: $0.detail, brand: $0.brand,
                                          category: $0.categoryRaw, per100g: .init($0.per100g), portions: $0.portions)
            }

        let meals = ((try? context.fetch(FetchDescriptor<Meal>(predicate: #Predicate { $0.isCustom }, sortBy: [SortDescriptor(\.name)]))) ?? [])
            .map { meal in
                ExportDocument.MealRecord(
                    slug: meal.slug, name: meal.name, subtitle: meal.subtitle, slots: meal.slotsRaw, tags: meal.tags,
                    prepMinutes: meal.prepMinutes, method: meal.method, nutritionPerServing: .init(meal.nutrition),
                    ingredients: meal.sortedIngredients.map { .init(foodSlug: $0.food?.slug, name: $0.name, grams: $0.grams) }
                )
            }

        let workouts = ((try? context.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt)]))) ?? [])
            .map { workout in
                ExportDocument.WorkoutRecord(
                    id: workout.id, day: workout.day, startedAt: workout.startedAt, endedAt: workout.endedAt,
                    kind: workout.kindRaw, title: workout.title, durationMinutes: workout.durationMinutes,
                    effort: workout.effort, note: workout.note,
                    exercises: workout.sortedExercises.map { entry in
                        .init(name: entry.name, exerciseSlug: entry.exercise?.slug, note: entry.note,
                              sets: entry.sortedSets.map {
                                  .init(weightKg: $0.weightKg, reps: $0.reps, isWarmup: $0.isWarmup, isDone: $0.isDone,
                                        seconds: $0.seconds, distanceMetres: $0.distanceMetres, completedAt: $0.completedAt)
                              })
                    }
                )
            }

        let records = ((try? context.fetch(FetchDescriptor<DayRecord>(sortBy: [SortDescriptor(\.day)]))) ?? [])
            .map {
                ExportDocument.DayRecordRecord(day: $0.day, waterMl: $0.waterMl, energy: $0.energy,
                                               sleepHours: $0.sleepHours, note: $0.note)
            }

        let glucose = fetchSorted(GlucoseReading.self, in: context).map {
            ExportDocument.GlucoseRecord(id: $0.id, takenAt: $0.takenAt, loggedAt: $0.loggedAt, mmolPerL: $0.mmolPerL,
                                         context: $0.contextRaw, note: $0.note)
        }
        let insulin = fetchSorted(InsulinDose.self, in: context).map {
            ExportDocument.InsulinRecord(id: $0.id, takenAt: $0.takenAt, loggedAt: $0.loggedAt, units: $0.units,
                                         kind: $0.kindRaw, name: $0.name, note: $0.note)
        }
        let pressure = fetchSorted(BloodPressureReading.self, in: context).map {
            ExportDocument.BloodPressureRecord(id: $0.id, takenAt: $0.takenAt, loggedAt: $0.loggedAt, systolic: $0.systolic,
                                               diastolic: $0.diastolic, pulse: $0.pulse, note: $0.note)
        }
        let measurements = fetchSorted(BodyMeasurement.self, in: context).map {
            ExportDocument.BodyMeasurementRecord(id: $0.id, takenAt: $0.takenAt, loggedAt: $0.loggedAt, kind: $0.kindRaw,
                                                 value: $0.value, unit: $0.kind.unit, note: $0.note)
        }
        let labs = fetchSorted(LabResult.self, in: context).map {
            ExportDocument.LabResultRecord(id: $0.id, takenAt: $0.takenAt, loggedAt: $0.loggedAt, kind: $0.kindRaw,
                                           value: $0.value, unit: $0.kind.unit, note: $0.note)
        }

        return ExportDocument(
            exportedAt: now,
            appVersion: appVersion,
            profile: profileRecord(profile),
            weights: weights, foodLogs: logs, plannedMeals: planned, customFoods: foods, customMeals: meals,
            workouts: workouts, dayRecords: records,
            glucoseReadings: glucose, insulinDoses: insulin, bloodPressureReadings: pressure,
            bodyMeasurements: measurements, labResults: labs
        )
    }

    /// Every health reading is filed by when it was taken, and these models all have that field.
    private static func fetchSorted<T: PersistentModel>(_ type: T.Type, in context: ModelContext) -> [T] where T: HealthTimed {
        ((try? context.fetch(FetchDescriptor<T>())) ?? []).sorted { $0.takenAt < $1.takenAt }
    }

    /// The profile part of the export. Settings keys its export file on this, so "what the export
    /// contains" has one definition.
    static func profileRecord(_ profile: Profile) -> ExportDocument.ProfileRecord {
        .init(name: profile.name, heightCm: profile.heightCm, birthYear: profile.birthYear, sex: profile.sexRaw,
              weightUnit: profile.bodyWeightUnitRaw, kcalTarget: profile.kcalTarget, proteinTarget: profile.proteinTarget,
              carbsTarget: profile.carbsTarget, fatTarget: profile.fatTarget, fibreTarget: profile.fibreTarget,
              waterTargetMl: profile.waterTargetMl, weeklyWorkoutTarget: profile.weeklyWorkoutTarget,
              goalWeightKg: profile.goalWeightKg, onboardedAt: profile.onboardedAt)
    }

    /// Writes the export to a temporary file and returns its location.
    static func writeFile(from context: ModelContext, now: Date = .now) throws -> URL {
        let data = try ExportEncoder.encode(build(from: context, now: now))
        let folder = FileManager.default.temporaryDirectory.appending(path: "export", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: ExportEncoder.fileName(for: now))
        try data.write(to: url, options: .atomic)
        return url
    }

    /// Removes every export file left in the temporary folder. They hold a full copy of the user's
    /// records, so they must not outlive the screen that made them or "Delete all my data".
    static func removeExportFiles() {
        let folder = FileManager.default.temporaryDirectory.appending(path: "export", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: folder)
    }

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

/// The health models share a `takenAt` date, which lets the export sort them with one helper.
private protocol HealthTimed { var takenAt: Date { get } }
extension GlucoseReading: HealthTimed {}
extension InsulinDose: HealthTimed {}
extension BloodPressureReading: HealthTimed {}
extension BodyMeasurement: HealthTimed {}
extension LabResult: HealthTimed {}
