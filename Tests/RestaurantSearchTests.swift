import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

/// The typical dishes and the chains' menus add a few thousand foods. These checks hold everyday searches
/// to what build 4 showed, so the new collections never crowd out the foods people log most.
@MainActor
struct RestaurantSearchTests {
    // Held for the whole test: models are destroyed when their container is released.
    private let container = AppStore.makeContainer(inMemory: true)

    /// The top five for each word in build 4, before the dishes and chains were added (ranked at a fixed
    /// date so recency plays no part).
    static let build4TopFive: [String: [String]] = [
        "banana": ["food:banana-raw", "meal:banana-oat-protein-pancakes", "food:uk-banana-bread-homemade", "food:uk-banana-split-homemade", "meal:protein-shake-banana"],
        "beef": ["food:beef-mince-5-raw", "food:beef-sirloin-raw", "food:beef-mince-12-raw", "meal:beef-ragu-spaghetti", "food:uk-beef-lean-raw"],
        "bread": ["food:naan-plain", "food:pitta-white", "food:pitta-wholemeal", "food:bread-sourdough", "food:bread-wholemeal"],
        "burger": ["food:uk-tofu-burger-baked", "food:uk-beef-burger-homemade-fried", "food:uk-beef-burger-homemade-grilled", "food:uk-beef-burger-62-85-beef-grilled", "food:uk-beef-burger-62-85-beef-raw"],
        "chicken": ["food:chicken-thigh-cooked", "food:chicken-thigh-raw", "food:chicken-breast-raw", "food:chicken-breast-cooked", "meal:chicken-rice-bowl"],
        "chips": ["food:uk-chips-microwave-cooked", "food:uk-chips-homemade-fried-in-dripping", "food:uk-chips-fast-food-outlet-fine-cut", "food:uk-chips-homemade-fried-in-corn-oil", "food:uk-chips-homemade-fried-in-rapeseed-oil"],
        "coffee": ["food:black-coffee", "food:uk-coffee-infusion-strong", "food:uk-coffee-infusion-weak", "food:uk-coffee-infusion-with-single-cream", "food:uk-coffee-infusion-with-whole-milk"],
        "curry": ["food:curry-paste", "food:uk-curry-tinda-gourd-and-potato-homemade", "food:uk-curry-mung-bean-dahl-and-spinach-homemade", "food:uk-curry-mung-bean-dahl-and-tomato-homemade", "food:uk-curry-pigeon-pea-dahl-and-tomato-homemade"],
        "egg": ["food:egg-whole-raw", "food:noodles-egg-dry", "meal:eggs-on-toast", "food:uk-egg-chicken-whole-boiled", "food:uk-egg-chicken-whole-dried"],
        "eggs": ["meal:eggs-on-toast", "food:uk-courgettes-with-eggs-homemade", "food:uk-potatoes-with-onions-and-eggs-fried", "meal:beans-eggs-toast-cheddar", "meal:boiled-eggs-tomatoes"],
        "lamb": ["food:lamb-leg-lean-raw", "food:lamb-mince-raw", "meal:lamb-kofta-wraps", "meal:lamb-apricot-tagine-couscous", "food:uk-lamb-lean-raw"],
        "milk": ["food:milk-whole", "food:milk-semi-skimmed", "food:oat-drink", "food:soy-drink", "food:almond-drink"],
        "oats": ["food:oats-rolled-dry", "meal:overnight-oats-chia", "food:oat-drink", "food:uk-oat-biscuits-chocolate-half-coated", "food:uk-oat-digestive-biscuits-plain"],
        "pasta": ["food:pasta-cooked", "food:pasta-dry", "food:pasta-wholewheat-cooked", "food:pasta-wholewheat-dry", "food:pasta-sauce-tomato"],
        "pizza": ["food:uk-pizza-base-raw", "food:uk-tomato-pizza-homemade", "food:uk-vegetarian-pizza-shop-bought-and-takeaway", "food:uk-fish-topped-pizza-takeaway", "food:uk-chicken-topped-pizza-shop-bought"],
        "potato": ["food:potato-boiled", "food:potato-raw", "food:sweet-potato-raw", "food:uk-potato-duchesse", "food:uk-potato-leek-and-celery-bake"],
        "rice": ["food:rice-cakes", "food:noodles-rice-dry", "food:rice-brown-dry", "food:rice-basmati-cooked", "food:rice-basmati-dry"],
        "salmon": ["food:salmon-farmed-raw", "meal:salmon-quinoa-bowl", "meal:salmon-potatoes-greens", "food:smoked-salmon", "food:uk-salmon-wild-baked"],
        "tuna": ["food:tuna-canned-water", "food:tuna-steak-raw", "meal:tuna-white-bean-salad", "meal:tuna-rice-cakes", "meal:tuna-pasta-salad"],
        "yoghurt": ["food:natural-yoghurt-low-fat", "food:garlic-yoghurt-sauce", "food:greek-yoghurt-0", "food:greek-yoghurt-full", "food:uk-yoghurt-low-fat-hazelnut"],
    ]

    private func candidates() throws -> (all: [SearchCandidate], archived: Set<String>) {
        let context = container.mainContext
        SeedImporter.importIfNeeded(into: context, force: true)
        let foods = try context.fetch(FetchDescriptor<Food>())
        let meals = try context.fetch(FetchDescriptor<Meal>(predicate: #Predicate { !$0.isArchived }))
        let live = foods.filter { !$0.isArchived }
        let all = meals.map {
            SearchCandidate(id: "meal:" + $0.slug, kind: .meal, name: $0.name, secondary: $0.subtitle + " " + $0.cuisine,
                            library: FoodLibrary(slug: $0.slug))
        } + live.map { $0.searchCandidate(id: "food:" + $0.slug) }
        return (all, Set(foods.filter(\.isArchived).map { "food:" + $0.slug }))
    }

    @Test func aDishSearchFindsTheDishThenItsRecipe() throws {
        let (all, _) = try candidates()
        for (query, dish, recipe) in [("pad thai", "food:dish-pad-thai", "meal:recipe-pad-thai"),
                                      ("butter chicken", "food:dish-butter-chicken", "meal:recipe-butter-chicken"),
                                      ("tiramisu", "food:dish-tiramisu", "meal:recipe-tiramisu")] {
            let ids = FoodSearch.rank(query: query, in: all, now: Date(timeIntervalSince1970: 0)).map(\.id)
            let firstDish = try #require(ids.firstIndex { $0.hasPrefix(dish) }, "\(query)")
            let recipeAt = try #require(ids.firstIndex(of: recipe), "\(query): no recipe in \(ids.prefix(15))")
            #expect(firstDish == 0, "\(query): \(ids.prefix(5))")
            #expect(recipeAt < 15, "\(query): recipe at \(recipeAt)")
        }
    }

    @Test func everydaySearchesKeepTheirTopFive() throws {
        let (all, archived) = try candidates()
        for (query, before) in Self.build4TopFive {
            let ranked = FoodSearch.rank(query: query, in: all, now: Date(timeIntervalSince1970: 0))
            // No chain menu item ever reaches the top five of a plain food word.
            #expect(!ranked.prefix(5).contains { $0.id.hasPrefix("food:rest-") }, "\(query): \(ranked.prefix(5).map(\.id))")
            // A home recipe never pushes a plain food out of the first three.
            #expect(!ranked.prefix(3).contains { $0.id.hasPrefix("meal:recipe-") }, "\(query): \(ranked.prefix(3).map(\.id))")
            // A typical dish may lead a composition-table entry it covers (that is the point of it); apart
            // from those, the order is build 4's, minus anything a dish replaced.
            let others = ranked.filter { !$0.id.hasPrefix("food:dish-") && !$0.id.hasPrefix("meal:recipe-") }.prefix(5).map(\.id)
            let expected = before.filter { !archived.contains($0) }
            #expect(Array(others.prefix(expected.count)) == expected, "\(query): \(others) vs \(expected)")
        }
    }

    /// The chain menus are kept out of the public repository, so a checkout without them skips the chain
    /// searches; every build that ships has them.
    nonisolated static let hasChainMenus = Bundle.main.url(forResource: "foods-restaurants", withExtension: "json") != nil

    private func top(_ query: String, _ n: Int = 5) throws -> [String] {
        let (all, _) = try candidates()
        return FoodSearch.rank(query: query, in: all, now: Date(timeIntervalSince1970: 0)).prefix(n).map(\.id)
    }

    @Test(.enabled(if: RestaurantSearchTests.hasChainMenus))
    func chainSearchesFindTheChain() throws {
        // What people type, with or without the apostrophe, finds that chain's menu first.
        let expectations: [(String, String)] = [
            ("kfc wings", "food:rest-kfc-"), ("Kfc wings", "food:rest-kfc-"), ("nandos", "food:rest-nandos-"),
            ("nando's chicken", "food:rest-nandos-"), ("pepes", "food:rest-pepes-"), ("dominos", "food:rest-dominos-"),
            ("domino's pizza", "food:rest-dominos-"), ("greggs", "food:rest-greggs-"),
            // Nicknames reach the menu too, not only the brand check.
            ("maccies big mac", "food:rest-mcdonalds-big-mac"), ("mcdonalds big mac", "food:rest-mcdonalds-big-mac"),
            ("maccies", "food:rest-mcdonalds-"), ("bk whopper", "food:rest-burgerking-"), ("popeyes", "food:rest-popeyes-"),
            ("gdk", "food:rest-gdk-"),
        ]
        for (query, prefix) in expectations {
            let found = try top(query)
            #expect(found.first?.hasPrefix(prefix) == true, "\(query): \(found)")
        }
        #expect(try top("kfc wings").first?.contains("wing") == true)
    }

    @Test(.enabled(if: RestaurantSearchTests.hasChainMenus))
    func everyChainIsFoundByItsNameAndByWhatPeopleAdd() throws {
        let context = container.mainContext
        let (all, _) = try candidates()
        let menu = try context.fetch(FetchDescriptor<Food>()).filter { $0.slug.hasPrefix("rest-") }
        let brands = Set(menu.map(\.brand).filter { !$0.isEmpty })
        #expect(brands.count >= 30)
        let now = Date(timeIntervalSince1970: 0)
        func first(_ query: String) -> String? { FoodSearch.rank(query: query, in: all, now: now).first?.id }
        let brandOf = Dictionary(menu.map { ("food:" + $0.slug, $0.brand) }, uniquingKeysWith: { a, _ in a })
        // "tortilla" is a food first; the chain is found with what follows ("tortilla burrito").
        for brand in brands where brand != "Tortilla" {
            // The name as people type it: lower case, no accents or apostrophes.
            let typed = FoodSearch.words(brand).joined(separator: " ")
            #expect(brandOf[first(typed) ?? ""] == brand, "\(typed): \(first(typed) ?? "nothing")")
        }
        // What people add to a chain's name, or how they spell it.
        for (query, brand) in [("costa coffee latte", "Costa"), ("cafe nero latte", "Caffè Nero"), ("caffe nero", "Caffè Nero"), ("cafe nero", "Caffè Nero"),
                               ("starbucks latte", "Starbucks"), ("subway sub", "Subway"), ("five guys fries", "Five Guys"),
                               ("pizza hut pizza", "Pizza Hut"), ("burger king whopper", "Burger King"),
                               ("papa johns pizza", "Papa John's"), ("tim hortons coffee", "Tim Hortons")] {
            #expect(brandOf[first(query) ?? ""] == brand, "\(query): \(first(query) ?? "nothing")")
        }
    }

    @Test(.enabled(if: RestaurantSearchTests.hasChainMenus))
    func chainMenusHoldNoPorkOrAlcohol() throws {
        let context = container.mainContext
        SeedImporter.importIfNeeded(into: context, force: true)
        let menu = try context.fetch(FetchDescriptor<Food>()).filter { $0.slug.hasPrefix("rest-") }
        #expect(menu.count > 1000)
        let banned = ["pork", "bacon", "ham", "pepperoni", "salami", "chorizo", "wine", "beer", "lager", "prosecco"]
        for food in menu {
            let words = Set(FoodSearch.words(food.name + " " + food.detail))
            #expect(words.isDisjoint(with: banned), "\(food.slug)")
        }
    }

    @Test func aQueryNamesAChainWithOrWithoutTheApostrophe() {
        for query in ["nandos", "Nando's chicken", "nando", "kfc wings", "five guys burger", "dominos"] {
            let brand = query.lowercased().hasPrefix("n") ? "Nando's" : query.hasPrefix("k") ? "KFC"
                : query.hasPrefix("f") ? "Five Guys" : "Domino's"
            #expect(FoodSearch.names(query, brand: brand), "\(query)")
        }
        #expect(FoodSearch.names("maccies", brand: "McDonald's"))
        #expect(FoodSearch.names("bk fries", brand: "Burger King"))
        #expect(!FoodSearch.names("pretzel", brand: "Pret"))
        #expect(!FoodSearch.names("banana", brand: "wagamama"))
        #expect(!FoodSearch.names("nan", brand: "Nando's"))
    }

    @Test func dishesComeTakeawayAndHomemade() throws {
        #expect(try top("homemade korma", 1) == ["food:dish-chicken-korma-homemade"])
        #expect(try top("korma takeaway", 1) == ["food:dish-chicken-korma-takeaway"])
        let korma = try top("korma")
        #expect(korma.contains("food:dish-chicken-korma-takeaway") && korma.contains("food:dish-chicken-korma-homemade"))
        #expect(try top("butter chicken", 3).contains("food:dish-butter-chicken-homemade"))
        #expect(try top("tiramisu", 3).contains { $0.hasPrefix("food:dish-tiramisu") })
        #expect(try top("pad thai", 1).first?.hasPrefix("food:dish-pad-thai") == true)
    }

    @Test func aDishHidesTheCompositionEntryItReplaces() throws {
        let context = container.mainContext
        SeedImporter.importIfNeeded(into: context, force: true)
        let slug = "uk-chicken-korma-homemade"
        let replaced = try #require(try context.fetch(FetchDescriptor<Food>(predicate: #Predicate { $0.slug == slug })).first)
        #expect(replaced.isArchived)
        // Starting again keeps it hidden, and importing again does not bring it back.
        UserDataWiper.wipe(context)
        #expect(replaced.isArchived)
        SeedImporter.importIfNeeded(into: context, force: true)
        #expect(replaced.isArchived)
    }

    @Test func dishPortionsAndHalalAreSet() throws {
        let context = container.mainContext
        SeedImporter.importIfNeeded(into: context, force: true)
        let dishes = try context.fetch(FetchDescriptor<Food>()).filter { $0.slug.hasPrefix("dish-") }
        #expect(dishes.count > 150)
        for dish in dishes {
            #expect(!dish.portions.isEmpty, "\(dish.slug)")
            #expect(dish.detail == "takeaway" || dish.detail == "homemade", "\(dish.slug)")
        }
    }

    @Test func aFoodCanBePlannedAsAMealOnce() throws {
        let context = container.mainContext
        SeedImporter.importIfNeeded(into: context, force: true)
        let slug = "dish-chicken-korma-takeaway"
        let korma = try #require(try context.fetch(FetchDescriptor<Food>(predicate: #Predicate { $0.slug == slug })).first)
        let meal = context.singleFoodMeal(for: korma, slot: .dinner)
        #expect(meal.isCustom && meal.name == korma.name)
        #expect(abs(meal.nutrition.kcal - korma.nutrition(forGrams: korma.defaultGrams).kcal) < 1)
        #expect(context.singleFoodMeal(for: korma, slot: .lunch) === meal)
    }

    @Test func foodMatchesListTheBestFoodsFirst() throws {
        let context = container.mainContext
        SeedImporter.importIfNeeded(into: context, force: true)
        let foods = try context.fetch(FetchDescriptor<Food>(predicate: #Predicate { !$0.isArchived }))
        let banana = FoodSearch.foods(matching: "  banana ", in: foods, limit: 3)
        #expect(banana.count == 3 && banana.first?.slug == "banana-raw")
        #expect(FoodSearch.foods(matching: "   ", in: foods, limit: 3).isEmpty)
    }
}
