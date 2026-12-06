import Foundation

// Pure models and formatting for the food log (no UI, no network), so the
// offline tests can compile this file on its own.

enum FoodCategory: String, Codable, CaseIterable, Identifiable {
    case breakfast, lunch, snacks, dinner
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

struct NutrientTotals: Codable, Equatable { var kcal, protein, carbs, fat, fibre: Double? }

struct LogEntryItem: Codable, Identifiable, Equatable {
    let id: String; let entryId: String; let ingredientId: String
    var grams, kcal, protein, carbs, fat: Double; var fibre: Double?
}

struct LogEntry: Codable, Identifiable, Equatable {
    let id: String
    var logDate: String
    var category: FoodCategory
    var kind: String
    var mealId: String?
    var displayName: String
    var portionFraction: Double?
    var grams: Double?
    var kcal, protein, carbs, fat: Double
    var fibre: Double?
    var voiceDraftId: String?
    var createdAt: Int
    var items: [LogEntryItem]?

    /// "1 meal", "½ meal", "1½ meals", "120 g", "3 items".
    var portionLabel: String {
        if kind == "meal" {
            let f = portionFraction ?? 1
            let whole = Int(f), rest = f - Double(whole)
            let fractions: [(Double, String)] = [(0.25, "¼"), (1.0 / 3, "⅓"), (0.5, "½"), (2.0 / 3, "⅔"), (0.75, "¾")]
            let glyph = fractions.first { abs($0.0 - rest) < 0.02 }?.1
            let number = rest < 0.02 ? "\(whole)" : glyph.map { whole == 0 ? $0 : "\(whole)\($0)" } ?? Food.number(f, decimals: 2)
            return f > 1 ? "\(number) meals" : "\(number) meal"
        }
        let count = items?.count ?? 0
        if count > 1 { return "\(count) items" }
        return grams.map { "\(Food.number($0)) g" } ?? ""
    }
}

struct Ingredient: Codable, Identifiable, Equatable, Hashable {
    let id: String
    var name: String
    var brand: String?
    var genericName: String?
    var isDefault: Bool
    var kcal, protein, carbs, fat: Double   // per 100 g
    var fibre: Double?
    var source: String
    var labelScanId: String?
    var archivedAt: Int?
    var createdAt, updatedAt: Int
}

/// Body for POST /ingredients and PATCH /ingredients/:id. brand, genericName and
/// fibre are always sent (null clears them); isDefault and labelScanId only when set.
struct IngredientInput: Encodable, Equatable {
    var name: String
    var brand: String?
    var genericName: String?
    var isDefault: Bool?
    var kcal, protein, carbs, fat: Double
    var fibre: Double?
    var labelScanId: String?

    enum CodingKeys: String, CodingKey { case name, brand, genericName, isDefault, kcal, protein, carbs, fat, fibre, labelScanId }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(brand, forKey: .brand)
        try c.encode(genericName, forKey: .genericName)
        try c.encodeIfPresent(isDefault, forKey: .isDefault)
        try c.encode(kcal, forKey: .kcal); try c.encode(protein, forKey: .protein)
        try c.encode(carbs, forKey: .carbs); try c.encode(fat, forKey: .fat)
        try c.encode(fibre, forKey: .fibre)
        try c.encodeIfPresent(labelScanId, forKey: .labelScanId)
    }
}

/// A saved meal as listed (no items; open it for those).
struct Meal: Codable, Identifiable, Equatable, Hashable {
    let id: String
    var name: String
    var notes: String?
    var archivedAt: Int?
    var createdAt, updatedAt: Int
}

struct MealItem: Codable, Identifiable, Equatable {
    let id: String; let mealId: String; let ingredientId: String
    var grams: Double
    var position: Int
    var ingredient: Ingredient
}

/// GET /meals/:id. Totals are for the whole raw recipe.
struct MealDetail: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    var notes: String?
    var archivedAt: Int?
    var createdAt, updatedAt: Int
    var items: [MealItem]
    var totals: NutrientTotals
    var rawGrams: Double
    var per100g: NutrientTotals?
}

/// A meal portion: a fraction of the recipe or raw grams of it.
enum FoodPortion: Encodable, Equatable {
    case fraction(Double), grams(Double)
    private enum Key: String, CodingKey { case fraction, grams }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        switch self {
        case .fraction(let f): try c.encode(f, forKey: .fraction)
        case .grams(let g): try c.encode(g, forKey: .grams)
        }
    }
}

/// PATCH /log/entries/:id: only the set fields are sent.
struct EntryChange: Encodable, Equatable {
    var date: String?
    var category: FoodCategory?
    var name: String?
    var portion: FoodPortion?
}

struct FoodTarget: Codable, Equatable {
    var effectiveFrom: String
    var kcal, protein, carbs, fat: Double
    var fibre: Double?
}

/// GET /days/:date. Categories are keyed by FoodCategory raw values.
struct DayLog: Codable, Equatable {
    let date: String
    var totals: NutrientTotals
    var target: FoodTarget?
    var categories: [String: [LogEntry]]

    func entries(_ category: FoodCategory) -> [LogEntry] { categories[category.rawValue] ?? [] }
    var isEmpty: Bool { FoodCategory.allCases.allSatisfy { entries($0).isEmpty } }
}

/// The server's error text is safe to show as is.
enum APIError: Error, Equatable {
    case unauthorized(String)
    case failed(status: Int, message: String)
    case offline

    var message: String {
        switch self {
        case .unauthorized(let m): return m
        case .failed(let status, let m): return status == 500 ? "Something went wrong. Try again." : m
        case .offline: return "You’re offline."
        }
    }

    /// Text to show for any error from the API; nil for a cancelled request (nothing to show).
    static func message(for error: Error) -> String? {
        if error is CancellationError { return nil }
        return (error as? APIError)?.message ?? "The server didn’t answer."
    }

    /// nil for 2xx; otherwise the error to throw, using the body's "error" text.
    static func from(status: Int, body: Data) -> APIError? {
        guard !(200..<300).contains(status) else { return nil }
        let text = (try? JSONDecoder().decode([String: String].self, from: body))?["error"] ?? "The server didn’t answer."
        return status == 401 ? .unauthorized(text) : .failed(status: status, message: text)
    }
}

enum Food {
    /// Dates are IST calendar days, "YYYY-MM-DD".
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Kolkata")!; return c
    }()
    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter(); f.calendar = calendar; f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: "en_GB"); f.dateFormat = format; return f
    }
    private static let iso: DateFormatter = {
        let f = formatter("yyyy-MM-dd"); f.locale = Locale(identifier: "en_US_POSIX"); return f
    }()

    static func day(_ date: Date) -> String { iso.string(from: date) }
    static func date(_ day: String) -> Date? { iso.date(from: day) }
    static func today(_ now: Date = Date()) -> String { self.day(now) }
    static func shift(_ day: String, by days: Int) -> String {
        guard let d = date(day), let moved = calendar.date(byAdding: .day, value: days, to: d) else { return day }
        return self.day(moved)
    }
    /// "Today", "Yesterday", or the weekday.
    static func title(_ day: String, now: Date = Date()) -> String {
        if day == today(now) { return "Today" }
        if day == shift(today(now), by: -1) { return "Yesterday" }
        return date(day).map { formatter("EEEE").string(from: $0) } ?? day
    }
    /// "Sunday, 6 December" for today; "1 December" (plus the year if it differs) otherwise.
    static func subtitle(_ day: String, now: Date = Date()) -> String {
        guard let d = date(day) else { return day }
        if day == today(now) { return formatter("EEEE, d MMMM").string(from: d) }
        let sameYear = calendar.component(.year, from: d) == calendar.component(.year, from: now)
        return formatter(sameYear ? "d MMMM" : "d MMMM yyyy").string(from: d)
    }

    /// A number typed in a form: "12,5" or " 12.5 " → 12.5. nil when empty, not a number, or negative.
    static func decimal(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")).flatMap { $0 >= 0 ? $0 : nil }
    }
    /// A number as editable text: no grouping, "." decimal, up to 3 decimals ("2000", "30.25").
    static func editable(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...3)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
    }

    /// Grouped number without trailing zeros: 1,399 · 83.5 · 0.
    static func number(_ value: Double, decimals: Int = 0) -> String {
        value.formatted(.number.precision(.fractionLength(0...decimals)).locale(Locale(identifier: "en_IN")))
    }
}
