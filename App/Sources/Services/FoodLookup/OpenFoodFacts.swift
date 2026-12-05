import Foundation

/// A product as described by Open Food Facts, reduced to what the app needs. Values are per 100 g.
nonisolated struct FoodProduct: Hashable, Sendable, Identifiable {
    var code: String
    var name: String
    var brand: String
    var per100g: Nutrition
    /// False when the energy or any of protein, carbs and fat is missing. Such products are shown but
    /// never logged without the user checking the numbers first.
    var isComplete: Bool
    var servingGrams: Double?
    var servingLabel: String?
    /// Guessed from Open Food Facts' category tags, so rows and the saved food get a fitting icon.
    var category: FoodCategory = .other

    var id: String { code }
}

nonisolated enum FoodLookupError: Error, Equatable, Sendable {
    case offline
    case notFound
    case unavailable

    /// Plain wording for the screen; never a raw system error.
    var message: String {
        switch self {
        case .offline: "You appear to be offline. Check your connection and try again."
        case .notFound: "That product is not in Open Food Facts yet."
        case .unavailable: "Open Food Facts is not responding right now. Try again in a moment."
        }
    }
}

/// Turns Open Food Facts JSON into `FoodProduct`s. Numbers arrive as numbers or strings, so every
/// read is tolerant, and a missing value is never treated as zero for energy or the main macros.
nonisolated enum OpenFoodFactsMapper {
    static func product(fromProductResponse data: Data) -> FoodProduct? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        if let status = number(root["status"]), status == 0 { return nil }
        guard let payload = root["product"] as? [String: Any] else { return nil }
        return product(from: payload, fallbackCode: root["code"] as? String)
    }

    static func products(fromSearchResponse data: Data) -> [FoodProduct] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let items = root["products"] as? [[String: Any]] else { return [] }
        var seen = Set<String>()
        return items.compactMap { product(from: $0, fallbackCode: nil) }
            .filter { !$0.code.isEmpty && seen.insert($0.code).inserted }
    }

    static func product(from json: [String: Any], fallbackCode: String?) -> FoodProduct? {
        let code = text(json["code"]) ?? fallbackCode ?? ""
        let rawName = (text(json["product_name"]) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // Products with no name at all cannot be recognised in a list.
        guard !rawName.isEmpty || !code.isEmpty else { return nil }
        let brand = ProductText.brand((text(json["brands"]) ?? "")
            .split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? "")
        let name = ProductText.name(rawName, brand: brand)

        let n = json["nutriments"] as? [String: Any] ?? [:]
        let kcal = energyKcal(n)
        let protein = number(n["proteins_100g"])
        let carbs = number(n["carbohydrates_100g"])
        let fat = number(n["fat_100g"])
        var salt = number(n["salt_100g"])
        if salt == nil, let sodium = number(n["sodium_100g"]) { salt = sodium * 2.5 }

        let nutrition = Nutrition(
            kcal: kcal ?? 0,
            protein: protein ?? 0,
            carbs: carbs ?? 0,
            fat: fat ?? 0,
            fibre: number(n["fiber_100g"]) ?? 0,
            sugars: number(n["sugars_100g"]) ?? 0,
            satFat: number(n["saturated-fat_100g"]) ?? 0,
            salt: salt ?? 0
        )
        // Nothing above 900 kcal per 100 g exists except pure fat, so larger values are data errors.
        let plausible = (kcal ?? 0) >= 0 && (kcal ?? 0) <= 950
        let complete = kcal != nil && protein != nil && carbs != nil && fat != nil && plausible

        let serving = servingGrams(quantity: json["serving_quantity"], size: text(json["serving_size"]))
        let label = text(json["serving_size"])?.trimmingCharacters(in: .whitespacesAndNewlines)
        return FoodProduct(
            code: code,
            name: name.isEmpty ? "Unnamed product" : name,
            brand: brand,
            per100g: nutrition,
            isComplete: complete,
            servingGrams: serving,
            servingLabel: (label?.isEmpty == false) ? label : nil,
            category: category(forTags: json["categories_tags"] as? [String] ?? [])
        )
    }

    /// First match wins, so specific groups come before broad ones: butter is fat before it is dairy, and
    /// an oat drink is a drink before it is a cereal. Tags are matched whole, never as substrings, because
    /// "en:plant-based-foods-and-beverages" contains "beverages".
    static let categoryRules: [(category: FoodCategory, tags: Set<String>)] = [
        (.fat, ["en:fats", "en:vegetable-oils", "en:olive-oils", "en:butters"]),
        (.dairy, ["en:dairies", "en:milks", "en:cheeses", "en:yogurts", "en:creams", "en:fermented-milk-products"]),
        (.drink, ["en:beverages", "en:plant-based-beverages", "en:waters", "en:fruit-juices", "en:sodas", "en:coffees", "en:teas"]),
        (.nutSeed, ["en:nuts", "en:seeds", "en:nuts-and-their-products", "en:nut-butters"]),
        (.sauce, ["en:sauces", "en:condiments", "en:dressings"]),
        (.legume, ["en:legumes", "en:legumes-and-their-products", "en:pulses", "en:tofu"]),
        (.protein, ["en:meats", "en:poultries", "en:fishes", "en:seafood", "en:eggs", "en:meat-alternatives"]),
        (.snack, ["en:snacks", "en:sweet-snacks", "en:salty-snacks", "en:confectioneries", "en:biscuits-and-cakes", "en:chocolates"]),
        (.grain, ["en:cereals-and-potatoes", "en:cereals-and-their-products", "en:breads", "en:pastas", "en:rices", "en:breakfast-cereals"]),
        (.fruit, ["en:fruits", "en:fruits-based-foods", "en:dried-fruits"]),
        (.veg, ["en:vegetables", "en:vegetables-based-foods"]),
    ]

    static func category(forTags tags: [String]) -> FoodCategory {
        let set = Set(tags)
        return categoryRules.first { !$0.tags.isDisjoint(with: set) }?.category ?? .other
    }

    /// kcal per 100 g, converting from kJ when only that is given.
    static func energyKcal(_ nutriments: [String: Any]) -> Double? {
        let kcal = number(nutriments["energy-kcal_100g"])
        let kj = number(nutriments["energy-kj_100g"]) ?? number(nutriments["energy_100g"])
        if let kcal, kcal > 0 || kj == nil || kj == 0 { return kcal }
        if let kj { return kj / 4.184 }
        return kcal
    }

    /// Grams in one serving: the numeric field when present, else the number in "30 g".
    static func servingGrams(quantity: Any?, size: String?) -> Double? {
        if let q = number(quantity), q > 0 { return q }
        guard let size else { return nil }
        let lower = size.lowercased()
        var digits = ""
        var rest = Substring(lower)
        while let c = rest.first, c.isNumber || c == "." || c == "," || c == " " {
            if c != " " { digits.append(c == "," ? "." : c) }
            rest = rest.dropFirst()
        }
        guard let value = Double(digits), value > 0 else { return nil }
        let unit = rest.trimmingCharacters(in: .whitespaces)
        if unit.hasPrefix("g") || unit.hasPrefix("ml") { return value }
        if unit.hasPrefix("kg") || unit.hasPrefix("l ") || unit == "l" { return value * 1000 }
        return nil
    }

    static func number(_ any: Any?) -> Double? {
        switch any {
        case let value as Double: return value.isFinite ? value : nil
        case let value as Int: return Double(value)
        case let value as NSNumber: return value.doubleValue.isFinite ? value.doubleValue : nil
        case let value as String:
            let cleaned = value.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
            return Double(cleaned)
        default: return nil
        }
    }

    private static func text(_ any: Any?) -> String? {
        switch any {
        case let value as String: return value
        case let value as NSNumber: return value.stringValue
        default: return nil
        }
    }
}

/// Open Food Facts text is typed by volunteers or copied from packs. Shouting text is calmed; mixed case
/// is left alone, because its capitals are usually deliberate.
nonisolated enum ProductText {
    static let keepUpper: Set<String> = ["UK", "UHT", "BBQ", "XL", "MSC", "RSPCA", "PGI", "PDO", "IPA", "USA", "B12", "D3"]

    static func name(_ raw: String, brand: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.filter(\.isLetter).count >= 4 else { return t }
        if t == t.lowercased() {
            return restoringBrand(in: capitalisingFirst(t), brand: brand)
        }
        guard t == t.uppercased() else { return t }
        // One short all-capital word is more likely an acronym than shouting.
        if !t.contains(" "), t.filter(\.isLetter).count <= 4 { return t }
        var calmed = t.lowercased(with: Locale(identifier: "en_GB"))
            .split(separator: " ", omittingEmptySubsequences: false)
            .map { word -> String in
                let bare = word.trimmingCharacters(in: .punctuationCharacters).uppercased()
                return keepUpper.contains(bare) ? word.uppercased() : String(word)
            }
            .joined(separator: " ")
        calmed = restoringBrand(in: calmed, brand: brand)
        return capitalisingFirst(calmed)
    }

    static func brand(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return t }
        if t == t.lowercased() { return t.capitalized(with: Locale(identifier: "en_GB")) }
        guard t == t.uppercased() else { return t }
        return t.split(separator: " ", omittingEmptySubsequences: false)
            .map { word -> String in
                let letters = word.allSatisfy(\.isLetter)
                return letters && word.count > 3 ? word.capitalized(with: Locale(identifier: "en_GB")) : String(word)
            }
            .joined(separator: " ")
    }

    private static func capitalisingFirst(_ text: String) -> String {
        guard let index = text.firstIndex(where: \.isLetter) else { return text }
        return text.replacingCharacters(in: index...index, with: text[index].uppercased())
    }

    private static func restoringBrand(in text: String, brand: String) -> String {
        // Whole words only: the brand "Ola" must not reach into "chocolate".
        let pattern = "\\b" + NSRegularExpression.escapedPattern(for: brand) + "\\b"
        guard !brand.isEmpty,
              let range = text.range(of: pattern, options: [.regularExpression, .caseInsensitive, .diacriticInsensitive]) else { return text }
        return text.replacingCharacters(in: range, with: brand)
    }
}

/// Small client for Open Food Facts. It only builds requests and maps responses; it holds no state.
nonisolated struct OpenFoodFactsClient: Sendable {
    static let fields = "code,product_name,brands,nutriments,serving_quantity,serving_size,categories_tags"
    static let userAgent = "NeffsHealth/0.1 (iOS)"

    var session: URLSession = .shared

    static func productURL(barcode: String) -> URL? {
        var components = URLComponents(string: "https://world.openfoodfacts.org/api/v2/product/\(barcode).json")
        components?.queryItems = [URLQueryItem(name: "fields", value: fields)]
        return components?.url
    }

    static func searchURL(query: String) -> URL? {
        var components = URLComponents(string: "https://world.openfoodfacts.org/cgi/search.pl")
        components?.queryItems = [
            URLQueryItem(name: "search_terms", value: query),
            URLQueryItem(name: "search_simple", value: "1"),
            URLQueryItem(name: "action", value: "process"),
            URLQueryItem(name: "json", value: "1"),
            URLQueryItem(name: "page_size", value: "20"),
            URLQueryItem(name: "fields", value: fields),
            URLQueryItem(name: "cc", value: "gb"),
        ]
        return components?.url
    }

    func product(barcode: String) async throws -> FoodProduct {
        let digits = barcode.filter(\.isNumber)
        guard !digits.isEmpty, let url = Self.productURL(barcode: digits) else { throw FoodLookupError.notFound }
        let data = try await fetch(url, notFoundOn404: true)
        guard let product = OpenFoodFactsMapper.product(fromProductResponse: data) else { throw FoodLookupError.notFound }
        return product
    }

    func search(_ query: String) async throws -> [FoodProduct] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = Self.searchURL(query: trimmed) else { return [] }
        let data = try await fetch(url, notFoundOn404: false)
        return OpenFoodFactsMapper.products(fromSearchResponse: data)
    }

    private func fetch(_ url: URL, notFoundOn404: Bool) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse {
                if http.statusCode == 404 && notFoundOn404 { throw FoodLookupError.notFound }
                guard (200..<300).contains(http.statusCode) else { throw FoodLookupError.unavailable }
            }
            return data
        } catch let error as FoodLookupError {
            throw error
        } catch let error as URLError {
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
                throw FoodLookupError.offline
            case .cancelled:
                throw CancellationError()
            default:
                throw FoodLookupError.unavailable
            }
        } catch {
            throw FoodLookupError.unavailable
        }
    }
}
