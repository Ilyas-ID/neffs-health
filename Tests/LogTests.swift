import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

// MARK: - Ranking

@Suite struct FoodSearchTests {
    private func candidate(_ name: String, secondary: String = "", favourite: Bool = false,
                           lastUsed: Date? = nil, count: Int = 0, archived: Bool = false) -> SearchCandidate {
        SearchCandidate(id: name, kind: .food, name: name, secondary: secondary,
                        isFavourite: favourite, lastUsed: lastUsed, useCount: count, isArchived: archived)
    }

    @Test func tiersAreOrderedExactPrefixWordContains() {
        let pool = [
            candidate("Grilled chicken wrap"),
            candidate("Chicken"),
            candidate("Chicken breast"),
            candidate("Spicy chickpea stew"),
            candidate("Turkey"),
        ]
        let names = FoodSearch.rank(query: "chicken", in: pool).map(\.name)
        #expect(names == ["Chicken", "Chicken breast", "Grilled chicken wrap"])
    }

    @Test func partialWordsMatchByPrefixThenContains() {
        let pool = [candidate("Wholemeal bread"), candidate("Bread roll"), candidate("Breadcrumbs, dry")]
        #expect(FoodSearch.rank(query: "brea", in: pool).first?.name == "Bread roll")
        #expect(FoodSearch.rank(query: "meal", in: pool).map(\.name) == ["Wholemeal bread"])
    }

    @Test func wordOrderAndAccentsDoNotMatter() {
        let pool = [candidate("Chicken breast, skinless"), candidate("Crème fraîche")]
        #expect(FoodSearch.rank(query: "breast chick", in: pool).map(\.name) == ["Chicken breast, skinless"])
        #expect(FoodSearch.rank(query: "creme", in: pool).map(\.name) == ["Crème fraîche"])
    }

    @Test func boostsNeverCrossTiers() {
        let now = Date()
        let strongBoost = candidate("Grilled chicken wrap", favourite: true, lastUsed: now, count: 50)
        let plain = candidate("Chicken salad")
        let ranked = FoodSearch.rank(query: "chicken", in: [strongBoost, plain], now: now).map(\.name)
        #expect(ranked == ["Chicken salad", "Grilled chicken wrap"])
    }

    @Test func boostsReorderWithinATier() {
        let now = Date()
        let favourite = candidate("Oats, rolled", favourite: true)
        let recent = candidate("Oat milk", lastUsed: now.addingTimeInterval(-3 * 86_400))
        let other = candidate("Oat bran")
        let ranked = FoodSearch.rank(query: "oat", in: [other, recent, favourite], now: now).map(\.name)
        #expect(ranked == ["Oats, rolled", "Oat milk", "Oat bran"])
    }

    @Test func archivedAndUnmatchedAreHidden() {
        let pool = [candidate("Rice", archived: true), candidate("Rice cakes"), candidate("Pasta")]
        #expect(FoodSearch.rank(query: "rice", in: pool).map(\.name) == ["Rice cakes"])
    }

    @Test func brandAndQualifierMatchAfterTheName() {
        let pool = [candidate("Hummus", secondary: "Tesco"), candidate("Tesco chicken")]
        #expect(FoodSearch.rank(query: "tesco", in: pool).map(\.name) == ["Tesco chicken", "Hummus"])
    }

    @Test func emptyQueryMatchesNothing() {
        #expect(FoodSearch.rank(query: "   ", in: [candidate("Rice")]).isEmpty)
    }
}

// MARK: - Open Food Facts mapping

@Suite struct OpenFoodFactsMappingTests {
    // Trimmed from a real product response.
    private let productJSON = """
    {"code":"5000159484695","status":1,"status_verbose":"product found","product":{
      "brands":"Twix, Mars","code":"5000159484695","product_name":"Twix glac\\u00e9",
      "serving_quantity":43.1,"serving_size":"43.1 gram",
      "nutriments":{"energy-kcal_100g":280.74,"energy-kj_100g":1179.8,"energy_100g":1179.8,
        "proteins_100g":2.78,"carbohydrates_100g":34.8,"fat_100g":14.62,"sugars_100g":25.52,
        "saturated-fat_100g":9.05,"salt_100g":0.255}}}
    """

    @Test func mapsAFullProduct() throws {
        let product = try #require(OpenFoodFactsMapper.product(fromProductResponse: Data(productJSON.utf8)))
        #expect(product.code == "5000159484695")
        #expect(product.name == "Twix glacé")
        #expect(product.brand == "Twix")
        #expect(product.isComplete)
        #expect(abs(product.per100g.kcal - 280.74) < 0.001)
        #expect(abs(product.per100g.protein - 2.78) < 0.001)
        #expect(abs(product.per100g.satFat - 9.05) < 0.001)
        #expect(product.servingGrams == 43.1)
    }

    @Test func convertsKilojoulesWhenKcalIsMissing() {
        let n: [String: Any] = ["energy_100g": 1000.0]
        #expect(abs((OpenFoodFactsMapper.energyKcal(n) ?? 0) - 239.0) < 0.1)
        let zeroKcal: [String: Any] = ["energy-kcal_100g": 0, "energy-kj_100g": 418.4]
        #expect(abs((OpenFoodFactsMapper.energyKcal(zeroKcal) ?? 0) - 100) < 0.1)
        let water: [String: Any] = ["energy-kcal_100g": 0, "energy-kj_100g": 0]
        #expect(OpenFoodFactsMapper.energyKcal(water) == 0)
    }

    @Test func readsNumbersSentAsStrings() throws {
        let json = """
        {"status":1,"product":{"code":"1","product_name":"Oat drink","serving_quantity":"250",
          "nutriments":{"energy-kcal_100g":"45,5","proteins_100g":"1.0","carbohydrates_100g":"6.7","fat_100g":"1.5","sodium_100g":"0.04"}}}
        """
        let product = try #require(OpenFoodFactsMapper.product(fromProductResponse: Data(json.utf8)))
        #expect(product.isComplete)
        #expect(abs(product.per100g.kcal - 45.5) < 0.001)
        #expect(product.servingGrams == 250)
        // Salt is derived from sodium when it is not given.
        #expect(abs(product.per100g.salt - 0.1) < 0.001)
    }

    @Test func missingNutritionIsFlaggedNotZeroed() throws {
        let json = """
        {"status":1,"product":{"code":"2","product_name":"Mystery bar","nutriments":{"energy-kcal_100g":410}}}
        """
        let product = try #require(OpenFoodFactsMapper.product(fromProductResponse: Data(json.utf8)))
        #expect(!product.isComplete)
        let none = try #require(OpenFoodFactsMapper.product(fromProductResponse: Data(#"{"status":1,"product":{"code":"3"}}"#.utf8)))
        #expect(!none.isComplete)
        #expect(none.name == "Unnamed product")
    }

    @Test func notFoundReturnsNil() {
        let json = #"{"code":"0000","status":0,"status_verbose":"product not found"}"#
        #expect(OpenFoodFactsMapper.product(fromProductResponse: Data(json.utf8)) == nil)
        #expect(OpenFoodFactsMapper.product(fromProductResponse: Data("not json".utf8)) == nil)
    }

    @Test func implausibleEnergyIsIncomplete() throws {
        let json = """
        {"status":1,"product":{"code":"4","product_name":"Typo","nutriments":{"energy-kcal_100g":5200,"proteins_100g":1,"carbohydrates_100g":1,"fat_100g":1}}}
        """
        #expect(try #require(OpenFoodFactsMapper.product(fromProductResponse: Data(json.utf8))).isComplete == false)
    }

    @Test func searchSkipsDuplicatesAndTolerantlyParses() {
        let json = """
        {"products":[
          {"code":"10","product_name":"Hummus","brands":"Tesco","nutriments":{"energy-kcal_100g":300,"proteins_100g":7,"carbohydrates_100g":9,"fat_100g":26}},
          {"code":"10","product_name":"Hummus again"},
          {"code":"11","product_name":"Tahini","nutriments":{}}
        ]}
        """
        let results = OpenFoodFactsMapper.products(fromSearchResponse: Data(json.utf8))
        #expect(results.map(\.code) == ["10", "11"])
        #expect(results[0].isComplete)
        #expect(!results[1].isComplete)
    }

    @Test func servingSizeTextIsUsedWhenQuantityIsMissing() {
        #expect(OpenFoodFactsMapper.servingGrams(quantity: nil, size: "30 g") == 30)
        #expect(OpenFoodFactsMapper.servingGrams(quantity: nil, size: "250ml") == 250)
        #expect(OpenFoodFactsMapper.servingGrams(quantity: nil, size: "1.5 kg") == 1500)
        #expect(OpenFoodFactsMapper.servingGrams(quantity: nil, size: "1 biscuit") == nil)
        #expect(OpenFoodFactsMapper.servingGrams(quantity: 0, size: nil) == nil)
    }

    @Test func requestsAreBuiltAsSpecified() throws {
        let product = try #require(OpenFoodFactsClient.productURL(barcode: "5000159484695"))
        #expect(product.absoluteString.hasPrefix("https://world.openfoodfacts.org/api/v2/product/5000159484695.json?fields="))
        let search = try #require(OpenFoodFactsClient.searchURL(query: "greek yoghurt & honey"))
        let items = URLComponents(url: search, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.first { $0.name == "search_terms" }?.value == "greek yoghurt & honey")
        #expect(items.first { $0.name == "page_size" }?.value == "20")
        #expect(items.first { $0.name == "cc" }?.value == "gb")
        #expect(OpenFoodFactsClient.userAgent == "NeffsHealth/0.1 (iOS)")
    }

    @Test func friendlyMessagesExist() {
        for error in [FoodLookupError.offline, .notFound, .unavailable] {
            #expect(!error.message.isEmpty)
        }
    }
}

// MARK: - Drafts

@Suite struct DraftTests {
    @Test func quickAddWorksOutKcalFromMacros() {
        var draft = QuickAddDraft(protein: 30, carbs: 40, fat: 10)
        #expect(draft.nutrition?.kcal == 370.0)
        draft.kcal = 500
        #expect(draft.nutrition?.kcal == 500)
        draft.kcal = 0
        #expect(draft.nutrition?.kcal == 370)
    }

    @Test func quickAddNeedsSomeEnergy() {
        #expect(QuickAddDraft().nutrition == nil)
        #expect(QuickAddDraft(name: "Biscuit").nutrition == nil)
        #expect(QuickAddDraft(kcal: 90).nutrition?.kcal == 90)
    }

    @Test func energyHintAppearsPastFifteenPercent() {
        var draft = FoodDraft(name: "Test")
        draft.per100g = Nutrition(kcal: 200, protein: 10, carbs: 20, fat: 8) // implies 192
        #expect(!draft.showsEnergyHint)
        draft.per100g.kcal = 300
        #expect(draft.showsEnergyHint)
        draft.per100g = Nutrition(kcal: 0, protein: 10)
        #expect(!draft.showsEnergyHint)
    }

    @Test func draftFromProductKeepsBarcodeAndServing() {
        let product = FoodProduct(code: "123", name: "Bar", brand: "Brand", per100g: Nutrition(kcal: 400),
                                  isComplete: false, servingGrams: 40, servingLabel: "40 g")
        let draft = FoodDraft(product: product)
        #expect(draft.barcode == "123")
        #expect(draft.portions.first?.grams == 40)
        #expect(draft.canSave)
        #expect(!FoodDraft().canSave)
    }

    @Test func amountStepsSnapToFives() {
        #expect(FoodAmountView.stepped(148, by: 1) == 150)
        #expect(FoodAmountView.stepped(150, by: 1) == 155)
        #expect(FoodAmountView.stepped(148, by: -1) == 145)
        #expect(FoodAmountView.stepped(150, by: -1) == 145)
        #expect(FoodAmountView.stepped(2, by: -1) == 0)
    }
}

// MARK: - Data

@MainActor
@Suite struct LogDataTests {
    private let container = AppStore.makeContainer(inMemory: true)

    private func food(_ name: String, kcal: Double = 100, barcode: String? = nil) -> Food {
        let food = Food(name: name, per100g: Nutrition(kcal: kcal, protein: 10, carbs: 10, fat: 1), barcode: barcode)
        container.mainContext.insert(food)
        return food
    }

    @Test func recentsAreDistinctNewestFirstAndLimited() {
        let context = container.mainContext
        let rice = food("Rice")
        let first = context.log(food: rice, grams: 150, slot: .lunch, day: .now.addingDays(-3))
        first.loggedAt = .now.addingDays(-3)
        let second = context.log(food: rice, grams: 200, slot: .dinner, day: .now.addingDays(-1))
        second.loggedAt = .now.addingDays(-1)
        let quick = context.quickAdd(title: "Biscuit", nutrition: Nutrition(kcal: 90), slot: .snack)
        quick.loggedAt = .now.addingDays(-2)

        let recents = RecentLogs.distinct(context.foodLogs(from: .now.addingDays(-10), through: .now))
        #expect(recents.map(\.title) == ["Rice", "Biscuit"])
        #expect(recents.first?.items.first?.grams == 200)
        #expect(RecentLogs.distinct(context.foodLogs(from: .now.addingDays(-10), through: .now), limit: 1).count == 1)
        #expect(RecentLogs.amountDescription(of: second) == "200 g")
        #expect(RecentLogs.amountDescription(of: quick) == "Quick add")
    }

    @Test func relogCopiesTheAmountAndTheSource() {
        let context = container.mainContext
        let oats = food("Oats", kcal: 370)
        let old = context.log(food: oats, grams: 60, slot: .breakfast, day: .now.addingDays(-1))
        let again = context.relog(old, slot: .snack, day: .now)
        #expect(again.slot == .snack)
        #expect(again.day == Date.now.dayStart)
        #expect(again.items.first?.grams == 60)
        #expect(abs(again.kcal - 222) < 0.001)
        #expect(again.persistentModelID != old.persistentModelID)
    }

    @Test func relogOfAnEstimateKeepsItsSnapshot() {
        let context = container.mainContext
        let old = context.quickAdd(title: "Café lunch", nutrition: Nutrition(kcal: 640, protein: 30), slot: .lunch,
                                   day: .now.addingDays(-2), source: .photoAI)
        let again = context.relog(old, slot: .dinner, day: .now)
        #expect(again.source == .photoAI)
        #expect(again.kcal == 640)
        #expect(again.slot == .dinner)
    }

    @Test func barcodeLookupAcceptsUpcAndEanForms() {
        let context = container.mainContext
        let bar = food("Bar", barcode: "0012345678905")
        #expect(context.food(withBarcode: "012345678905")?.persistentModelID == bar.persistentModelID)
        #expect(context.food(withBarcode: "0012345678905") != nil)
        #expect(context.food(withBarcode: "999") == nil)
        #expect(context.food(withBarcode: "") == nil)
    }

    @Test func productBecomesACustomFoodWithItsServing() {
        let product = FoodProduct(code: "42", name: "Granola", brand: "Mill", per100g: Nutrition(kcal: 450, protein: 9, carbs: 62, fat: 17),
                                  isComplete: true, servingGrams: 45, servingLabel: "45 g")
        let made = product.makeFood()
        #expect(made.isCustom)
        #expect(made.barcode == "42")
        #expect(made.defaultGrams == 45)
        #expect(made.brand == "Mill")
    }

    @Test func sessionUndoRemovesTheEntryAndRestoresStats() {
        let context = container.mainContext
        let session = LogSession()
        let oats = food("Oats")
        let before = oats.lastUsedAt
        let undo = LogSession.UndoState(foodLastUsedAt: .some(before), food: oats)
        let entry = context.log(food: oats, grams: 50, slot: .breakfast)
        session.record(entry, message: "Added Oats", undo: undo)
        #expect(session.itemCount == 1)
        #expect(session.kcal == 50)
        #expect(oats.lastUsedAt != nil)
        session.undoLast(in: context)
        #expect(session.itemCount == 0)
        #expect(oats.lastUsedAt == nil)
        #expect(context.foodLogs(on: .now).isEmpty)
    }
}
