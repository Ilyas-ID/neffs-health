import Foundation
import SwiftData
import Testing
import UIKit
@testable import NeffsHealth

// MARK: - Totals (log-food#14)

@Suite struct W2TotalsTests {
    @Test func displayTotalComposes() {
        let a = Nutrition(kcal: 577.6, protein: 42.6), b = Nutrition(kcal: 808.6, protein: 46.6)
        #expect([a, b].displayTotal().kcal == 1387)
        #expect([a, b].displayTotal().kcal == [a].displayTotal().kcal + [b].displayTotal().kcal)
        #expect([a, b].displayTotal().protein == 90)
        // The plain total keeps full precision for maths such as averages.
        #expect(abs([a, b].total().kcal - 1386.2) < 0.001)
    }

    @MainActor
    @Test func aDaySummaryEqualsTheSumOfItsSlots() {
        let container = AppStore.makeContainer(inMemory: true)
        let context = container.mainContext
        context.quickAdd(title: "A", nutrition: Nutrition(kcal: 577.6), slot: .lunch)
        context.quickAdd(title: "B", nutrition: Nutrition(kcal: 808.6), slot: .dinner)
        let summary = DaySummary(day: .now.dayStart, logs: context.foodLogs(on: .now), workouts: [], weight: nil,
                                 record: nil, targets: Nutrition(kcal: 2_000), waterTargetMl: 2_000)
        let slotSum = MealSlot.allCases.reduce(0) { $0 + summary.eaten(in: $1).kcal }
        #expect(summary.eaten.kcal == slotSum)
        #expect(summary.eaten.kcal == 1387)
    }
}

// MARK: - New food (log-food#17, #29, #19)

@Suite struct W2FoodDraftTests {
    @Test func foodDraftNeedsSomeEnergy() {
        var draft = FoodDraft(name: "flaxjack")
        #expect(!draft.canSave)
        draft.per100g = Nutrition(protein: 10, carbs: 5)
        #expect(draft.canSave)
        #expect(draft.savedPer100g.kcal == 60)
        draft.per100g = Nutrition(kcal: 120, protein: 10)
        #expect(draft.savedPer100g.kcal == 120)
        draft.name = "   "
        #expect(!draft.canSave)
    }

    @Test func searchTextSeedsASentenceCaseName() {
        #expect("flaxjack".asSuggestedName == "Flaxjack")
        #expect("  greek yoghurt ".asSuggestedName == "Greek yoghurt")
        #expect("McVitie's digestive".asSuggestedName == "McVitie's digestive")
        #expect("".asSuggestedName == "")
        #expect("7up".asSuggestedName == "7up")
    }

    @Test func barcodeNumbersAreCheckedBeforeALookup() {
        for good in ["5000159484695", "036000291452", "96385074", "04252614"] {
            #expect(BarcodeNumber.problem(good) == nil, "\(good)")
        }
        #expect(BarcodeNumber.problem("5000159484694") == .checkDigit)
        #expect(BarcodeNumber.problem("1234567") == .length)
        #expect(BarcodeNumber.problem("123456789") == .length)
        #expect(BarcodeNumber.problem("") == .length)
    }

    @Test func aProductDraftCarriesItsCategory() {
        var product = FoodProduct(code: "1", name: "Oat drink", brand: "Oatly", per100g: Nutrition(kcal: 45),
                                  isComplete: false, servingGrams: nil, servingLabel: nil)
        product.category = .drink
        #expect(FoodDraft(product: product).category == .drink)
        #expect(product.makeFood().category == .drink)
    }
}

// MARK: - Online results (log-food#18)

@Suite struct W2OnlineProductTests {
    @Test func shoutingNamesAreCalmedAndMixedCaseIsKept() {
        #expect(ProductText.name("SEMI OAT DRINK", brand: "") == "Semi oat drink")
        #expect(ProductText.name("MINOR FIGURES BARISTA OAT (ORGANIC)", brand: "Minor Figures") == "Minor Figures barista oat (organic)")
        #expect(ProductText.name("UHT WHOLE MILK", brand: "") == "UHT whole milk")
        #expect(ProductText.name("Twix glacé", brand: "") == "Twix glacé")
        #expect(ProductText.name("Oat Drink Whole", brand: "") == "Oat Drink Whole")
        #expect(ProductText.name("CHOCOLATE ICE CREAM", brand: "Ola") == "Chocolate ice cream")
        #expect(ProductText.name("oat drink", brand: "Oatly") == "Oat drink")
        #expect(ProductText.name("KTC", brand: "") == "KTC")
    }

    @Test func brandsAreTidied() {
        #expect(ProductText.brand("alpro") == "Alpro")
        #expect(ProductText.brand("BRAMWELLS") == "Bramwells")
        #expect(ProductText.brand("M&S") == "M&S")
        #expect(ProductText.brand("Oatly") == "Oatly")
    }

    @Test func categoriesComeFromTheOpenFoodFactsTags() {
        typealias M = OpenFoodFactsMapper
        #expect(M.category(forTags: ["en:beverages", "en:cereals-and-potatoes", "en:oat-based-drinks"]) == .drink)
        #expect(M.category(forTags: ["en:dairies", "en:fats", "en:butters"]) == .fat)
        #expect(M.category(forTags: ["en:legumes-and-their-products", "en:nuts-and-their-products"]) == .nutSeed)
        #expect(M.category(forTags: ["en:snacks", "en:cereals-and-potatoes"]) == .snack)
        #expect(M.category(forTags: ["en:dairies", "en:yogurts"]) == .dairy)
        #expect(M.category(forTags: ["en:plant-based-foods-and-beverages"]) == .other)
        #expect(M.category(forTags: []) == .other)
    }

    @Test func aSearchItemMapsItsCategoryAndName() throws {
        let json = #"{"products":[{"code":"1","product_name":"OAT DRINK","brands":"alpro","categories_tags":["en:beverages"],"nutriments":{"energy-kcal_100g":40,"proteins_100g":1,"carbohydrates_100g":6,"fat_100g":1.5}}]}"#
        let products = OpenFoodFactsMapper.products(fromSearchResponse: Data(json.utf8))
        let product = try #require(products.first)
        #expect(product.name == "Oat drink")
        #expect(product.brand == "Alpro")
        #expect(product.category == .drink)
    }
}

// MARK: - Search ranking (log-food#38, lead decision on generic queries)

@MainActor
struct W2RankingTests {
    private let container = AppStore.makeContainer(inMemory: true)

    private func importedCandidates() throws -> [SearchCandidate] {
        let context = container.mainContext
        SeedImporter.importIfNeeded(into: context, force: true)
        return try context.fetch(FetchDescriptor<Food>()).map { $0.searchCandidate(id: $0.slug) }
    }

    @Test func chickenPutsAPlainBreastInTheTopThree() throws {
        let candidates = try importedCandidates()
        let top = FoodSearch.rank(query: "chicken", in: candidates).prefix(3)
        #expect(top.contains { $0.name == "Chicken breast" }, "\(top.map(\.name))")
        // The hand-checked foods lead; none of the first four is a composite dish from the UK tables.
        #expect(FoodSearch.rank(query: "chicken", in: candidates).prefix(4).allSatisfy { $0.isCurated })
    }

    @Test func chickenPutsAPlainBreastFirstEvenWithFrequentlyLoggedMeals() throws {
        var candidates = try importedCandidates()
        let meals = try container.mainContext.fetch(FetchDescriptor<Meal>())
        candidates += meals.map {
            SearchCandidate(id: "meal:" + $0.slug, kind: .meal, name: $0.name, lastUsed: .now, useCount: 10)
        }
        #expect(meals.contains { $0.name.lowercased().contains("chicken") })
        let top = FoodSearch.rank(query: "chicken", in: candidates).prefix(3)
        #expect(top.contains { $0.name == "Chicken breast" }, "\(top.map(\.name))")
        #expect(top.allSatisfy { $0.kind == .food })
    }

    @Test func rowCaptionNeverRepeatsTheDetailShownInTheTitle() {
        let food = Food(slug: "x", name: "Chicken thigh", detail: "skinless, raw", brand: "Tesco", category: .protein,
                        per100g: Nutrition(kcal: 120, protein: 20, carbs: 0, fat: 4))
        #expect(!food.rowCaption.contains("skinless"))
        #expect(food.rowCaption == "Tesco")
    }

    @Test func readyFoodsOutrankIngredientsAndDetailOnlyMatches() throws {
        let candidates = try importedCandidates()
        let chapati = FoodSearch.rank(query: "chapati", in: candidates).prefix(2).map(\.name)
        #expect(chapati.contains { $0.contains("Chapati / roti") }, "\(chapati)")
        let milk = FoodSearch.rank(query: "semi-skimmed milk", in: candidates).prefix(2).map(\.name)
        #expect(milk.contains { $0.hasPrefix("Milk") }, "\(milk)")
    }

    @Test func curatedFoodsBeatUKTablesOnAnEqualMatch() {
        let pool = [SearchCandidate(id: "uk", kind: .food, name: "Chicken", isCurated: false),
                    SearchCandidate(id: "mine", kind: .food, name: "Chicken breast", isCurated: true)]
        #expect(FoodSearch.rank(query: "chicken", in: pool).map(\.id) == ["mine", "uk"])
    }

    @Test func aNameMatchBeatsADetailOnlyMatch() {
        func candidate(_ name: String, _ secondary: String) -> SearchCandidate {
            SearchCandidate(id: name, kind: .food, name: name, secondary: secondary)
        }
        let pool = [candidate("Egg", "scrambled with semi-skimmed milk"), candidate("Tea", "with semi-skimmed milk"),
                    candidate("Milk", "semi-skimmed")]
        #expect(FoodSearch.rank(query: "semi-skimmed milk", in: pool).map(\.name).first == "Milk")
    }
}

// MARK: - Icons (log-food#35, #36)

@MainActor
@Suite struct W2SymbolTests {
    private let container = AppStore.makeContainer(inMemory: true)

    @Test func meatAndEggsAreNeverAFish() {
        for name in ["Beef mince, 5% fat", "Chicken breast", "Egg", "Lamb curry"] {
            #expect(FoodCategory.tileSymbol(name: name, category: .protein) == "fork.knife")
        }
    }

    @Test func seafoodMatchesByWordPluralAndCompound() {
        for name in ["Salmon fillet", "King prawns", "Sardines", "Cuttlefish", "Fish fingers", "Fishcakes"] {
            #expect(FoodCategory.tileSymbol(name: name, category: .protein) == "fish", "\(name)")
        }
    }

    @Test func soupsBakesAndCrisps() {
        #expect(FoodCategory.tileSymbol(name: "Carrot and coriander soup", category: .sauce) == "cup.and.heat.waves")
        #expect(FoodCategory.tileSymbol(name: "Tomato ketchup", category: .sauce) == "frying.pan")
        #expect(FoodCategory.tileSymbol(name: "Banana bread", category: .snack) == "birthday.cake")
        #expect(FoodCategory.tileSymbol(name: "Crisps", category: .snack) == "popcorn")
    }

    @Test func noCategoryReusesAMealSlotSymbol() {
        let slots = Set(MealSlot.allCases.map(\.symbol))
        #expect(slots.count == MealSlot.allCases.count)
        for category in FoodCategory.allCases { #expect(!slots.contains(category.symbol), "\(category)") }
    }

    @Test func everySymbolExistsOnThisSDK() {
        var names = Set(FoodCategory.allCases.map(\.symbol) + MealSlot.allCases.map(\.symbol))
        names.formUnion(["fish", "cup.and.heat.waves", "popcorn", "keyboard.chevron.compact.down", "globe", "pencil.line"])
        for name in names { #expect(UIImage(systemName: name) != nil, "\(name)") }
    }

    @Test func todayRowsUseTheFoodOrAPencilNotTheSlot() {
        let context = container.mainContext
        let banana = Food(name: "Banana", category: .fruit, per100g: Nutrition(kcal: 89))
        context.insert(banana)
        let quick = context.quickAdd(title: "Flat white", nutrition: Nutrition(kcal: 120), slot: .lunch)
        let logged = context.log(food: banana, grams: 110, slot: .lunch)
        #expect(quick.placeholderSymbol == "pencil.line")
        #expect(quick.placeholderSymbol != MealSlot.lunch.symbol)
        #expect(logged.placeholderSymbol == FoodCategory.fruit.symbol)
        let salmon = Food(name: "Salmon fillet", category: .protein, per100g: Nutrition(kcal: 200))
        context.insert(salmon)
        #expect(context.log(food: salmon, grams: 120, slot: .dinner).placeholderSymbol == "fish")
        let blank = context.quickAdd(title: "", nutrition: Nutrition(kcal: 50), slot: .snack)
        #expect(RecentLogs.amountDescription(of: blank) == blank.title)
        #expect(RecentLogs.amountDescription(of: logged) == "110 g")
    }
}

// MARK: - Captions, amounts and sessions

@MainActor
@Suite struct W2LogSessionTests {
    private let container = AppStore.makeContainer(inMemory: true)

    @Test func captionsNeverBreakAtTheDotOrBeforeTheUnit() {
        let portion = FoodPortion(label: "1 medium banana", grams: 110)
        #expect(portion.captionTitle == "1 medium banana\u{00A0}·\u{00A0}110\u{00A0}g")
        #expect(portion.displayTitle == "1 medium banana · 110 g")
        #expect(LogCaption.join(["", "peeled, raw", "110\u{00A0}g"]) == "peeled, raw\u{00A0}·\u{00A0}110\u{00A0}g")
    }

    @Test func sessionNamesTheSlotsItsEntriesWentInto() {
        let context = container.mainContext
        let session = LogSession()
        let oats = Food(name: "Oats", per100g: Nutrition(kcal: 100))
        context.insert(oats)
        session.record(context.log(food: oats, grams: 50, slot: .dinner), message: "Added Oats")
        session.record(context.log(food: oats, grams: 50, slot: .breakfast), message: "Added Oats")
        session.record(context.log(food: oats, grams: 50, slot: .dinner), message: "Added Oats")
        #expect(session.slots == [.breakfast, .dinner])
    }

    @Test func undoingAPlannedLogPutsThePlanBackToOpen() throws {
        let context = container.mainContext
        let meal = Meal(name: "Dal", slots: [.dinner])
        context.insert(meal)
        let plan = context.plan(meal: meal, slot: .dinner, day: .now)
        let session = LogSession()
        let entry = try #require(context.logPlanned(plan))
        session.record(entry, message: "Logged Dal", planned: plan)
        session.undoLast(in: context)
        #expect(plan.isOpen(given: Set(context.foodLogs(on: .now).map(\.persistentModelID))))
        #expect(context.foodLogs(on: .now).isEmpty)
    }

    @Test func undoingAnUnplannedLogUnlinksItsPlan() throws {
        let context = container.mainContext
        let meal = Meal(name: "Dal", slots: [.dinner])
        context.insert(meal)
        let plan = context.plan(meal: meal, slot: .dinner, day: .now)
        let session = LogSession()
        let entry = context.quickAdd(title: "Dal", nutrition: Nutrition(kcal: 300), slot: .dinner)
        plan.log = entry
        session.record(entry, message: "Logged Dal")
        session.undoLast(in: context)
        #expect(plan.log == nil)
        #expect(plan.isOpen(given: []))
        #expect(context.foodLogs(on: .now).isEmpty)
    }

    @Test func deletingALogUnlinksThePlanThatPointedAtIt() {
        let context = container.mainContext
        let meal = Meal(name: "Dal", slots: [.dinner])
        context.insert(meal)
        let plan = context.plan(meal: meal, slot: .dinner, day: .now)
        let entry = context.quickAdd(title: "Estimate", nutrition: Nutrition(kcal: 300), slot: .dinner)
        plan.log = entry
        context.deleteLog(entry)
        #expect(plan.log == nil)
        #expect(context.foodLogs(on: .now).isEmpty)
    }

    @Test func restoringASnapshotPutsTheEntryBackExactly() throws {
        let context = container.mainContext
        let rice = Food(name: "Rice", category: .grain, per100g: Nutrition(kcal: 130, carbs: 28))
        let dal = Food(name: "Dal", category: .protein, per100g: Nutrition(kcal: 100, protein: 8))
        let egg = Food(name: "Egg", category: .protein, per100g: Nutrition(kcal: 150, protein: 12))
        [rice, dal, egg].forEach(context.insert)
        let log = context.log(food: rice, grams: 100, slot: .lunch)
        let dalItem = FoodLogItem(name: "Dal", grams: 200, nutrition: dal.nutrition(forGrams: 200), food: dal, order: 1)
        context.insert(dalItem)
        dalItem.log = log
        log.recalculateFromItems()
        log.title = "Rice and dal"
        log.note = "original note"
        let day = log.day
        let nutrition = log.nutrition
        let snapshot = FoodLogSnapshot(log)

        log.title = "Changed"; log.slot = .dinner; log.day = Date.now.addingDays(-3); log.note = "changed"
        log.sortedItems[0].setGrams(300)
        let extra = FoodLogItem(name: "Egg", grams: 50, nutrition: egg.nutrition(forGrams: 50), food: egg, order: 2)
        context.insert(extra)
        extra.log = log
        let removed = log.sortedItems[1]
        context.delete(removed)
        log.items.removeAll { $0.persistentModelID == removed.persistentModelID }
        log.recalculateFromItems()

        snapshot.restore(log, in: context)
        #expect(log.title == "Rice and dal")
        #expect(log.slot == .lunch)
        #expect(log.day == day)
        #expect(log.note == "original note")
        #expect(log.nutrition == nutrition)
        #expect(log.sortedItems.map(\.name) == ["Rice", "Dal"])
        #expect(log.sortedItems.map(\.grams) == [100, 200])
    }

    @Test func foodsWithNoEnergyCanSaveOnlyWhenZeroWasTyped() {
        let draft = FoodDraft(name: "Black coffee")
        #expect(!draft.canSave)
        #expect(draft.canSave(typedEnergy: true))
        #expect(!FoodDraft(name: "  ").canSave(typedEnergy: true))
    }

    @Test func amountsStopAtTheEditorsCeiling() {
        #expect(AmountField.accepts("5000", max: FoodAmountView.maxGrams))
        #expect(!AmountField.accepts("5001", max: FoodAmountView.maxGrams))
        #expect(!AmountField.accepts("5000.5", max: FoodAmountView.maxGrams))
        #expect(AmountField.accepts("12.", max: FoodAmountView.maxGrams))
        #expect(AmountField.accepts("", max: FoodAmountView.maxGrams))
        #expect(min(FoodAmountView.maxGrams, FoodAmountView.stepped(4998, by: 1)) == 5000)
    }

    @Test func logDayPhraseReadsInASentence() {
        #expect(Date.now.logDayPhrase == "today\u{2019}s log")
        #expect(Date.now.addingDays(-1).logDayPhrase == "yesterday\u{2019}s log")
        let older = Date.now.addingDays(-20)
        #expect(older.logDayPhrase.hasPrefix("your log for "))
        #expect(older.logDayPhrase == "your log for " + older.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
    }

}

@Suite struct W2KindOrderTests {
    @Test func aPlainFoodComesBeforeAMealOnAnEqualMatch() {
        let pool = [SearchCandidate(id: "meal", kind: .meal, name: "Chicken & rice bowl"),
                    SearchCandidate(id: "food", kind: .food, name: "Chicken breast")]
        #expect(FoodSearch.rank(query: "chicken", in: pool).map(\.id) == ["food", "meal"])
    }
}
