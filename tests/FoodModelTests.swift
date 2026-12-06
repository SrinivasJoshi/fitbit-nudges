import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) { if !ok { failures += 1; print("FAIL line \(line): \(what)") } }

@main struct FoodModelTests {
    static func main() {
        // The GET /days example from docs/NUTRITION-API.md, with one meal and one ingredient entry.
        let dayJSON = """
        {"date":"2026-12-06","totals":{"kcal":1450,"protein":92,"carbs":160,"fat":48,"fibre":null},
         "target":{"effectiveFrom":"2026-12-01","kcal":2000,"protein":140,"carbs":200,"fat":60,"fibre":30},
         "progress":{"kcal":0.725,"protein":0.66,"carbs":0.8,"fat":0.8,"fibre":null},
         "categories":{"breakfast":[
           {"id":"a","logDate":"2026-12-06","category":"breakfast","kind":"meal","mealId":"m","displayName":"Matar Paneer",
            "portionFraction":0.5,"grams":210,"kcal":342,"protein":21,"carbs":14,"fat":23,"fibre":null,"voiceDraftId":null,
            "createdAt":1765000000000,"items":[]},
           {"id":"b","logDate":"2026-12-06","category":"breakfast","kind":"ingredients","mealId":null,"displayName":"Banana",
            "portionFraction":null,"grams":120,"kcal":107,"protein":1.3,"carbs":27,"fat":0.4,"fibre":3.1,"voiceDraftId":null,
            "createdAt":1765000000001,"items":[{"id":"i","entryId":"b","ingredientId":"g","grams":120,"kcal":107,"protein":1.3,"carbs":27,"fat":0.4,"fibre":3.1}]}
         ],"lunch":[],"snacks":[],"dinner":[]}}
        """
        let day = try! JSONDecoder().decode(DayLog.self, from: Data(dayJSON.utf8))
        check(day.totals.fibre == nil, "null fibre stays unknown")
        check(day.target?.kcal == 2000, "target decoded")
        check(day.entries(.breakfast).map(\.portionLabel) == ["½ meal", "120 g"], "portion labels \(day.entries(.breakfast).map(\.portionLabel))")
        check(!day.isEmpty && day.entries(.dinner).isEmpty, "empty categories")

        // A day with no target: target is null.
        let bare = try! JSONDecoder().decode(DayLog.self, from: Data("""
        {"date":"2026-12-05","totals":{"kcal":0,"protein":0,"carbs":0,"fat":0,"fibre":null},"target":null,"progress":null,
         "categories":{"breakfast":[],"lunch":[],"snacks":[],"dinner":[]}}
        """.utf8))
        check(bare.target == nil && bare.isEmpty, "no target, empty day")

        // Portion labels for meals.
        func meal(_ f: Double) -> LogEntry {
            LogEntry(id: "x", logDate: "", category: .lunch, kind: "meal", mealId: nil, displayName: "", portionFraction: f, grams: nil,
                     kcal: 0, protein: 0, carbs: 0, fat: 0, fibre: nil, voiceDraftId: nil, createdAt: 0, items: [])
        }
        check(meal(1).portionLabel == "1 meal", "whole meal")
        check(meal(1.5).portionLabel == "1½ meals", "one and a half \(meal(1.5).portionLabel)")
        check(meal(2).portionLabel == "2 meals", "two meals")
        check(meal(0.4).portionLabel == "0.4 meal", "odd fraction \(meal(0.4).portionLabel)")

        // Errors: the server's text is shown; 401 means log in again; 500 is generic.
        check(APIError.from(status: 200, body: Data()) == nil, "2xx is not an error")
        check(APIError.from(status: 401, body: Data(#"{"error":"wrong password"}"#.utf8)) == .unauthorized("wrong password"), "401")
        check(APIError.from(status: 429, body: Data(#"{"error":"too many attempts"}"#.utf8))?.message == "too many attempts", "429 message")
        check(APIError.from(status: 500, body: Data(#"{"error":"internal error"}"#.utf8))?.message == "Something went wrong. Try again.", "500 generic")
        check(APIError.from(status: 502, body: Data("<html>".utf8))?.message == "The server didn’t answer.", "non-JSON body")

        // Login lockout: the wait comes from the 429 text; other errors don't lock.
        check(APIError.failed(status: 429, message: "too many wrong attempts, try again in 15 minutes").lockout == 900, "429 lockout")
        check(APIError.failed(status: 429, message: "slow down").lockout == 900 && APIError.unauthorized("wrong password").lockout == nil, "lockout fallback")

        // Offline cache: a day survives an encode/decode round trip.
        check(try! JSONDecoder().decode(DayLog.self, from: JSONEncoder().encode(day)) == day, "day round trip")

        // Cancelled requests show nothing; everything else has text.
        check(APIError.message(for: CancellationError()) == nil, "cancel is silent")
        check(APIError.message(for: APIError.offline) == "You’re offline.", "offline text")

        // Request bodies: PATCH relies on null clearing brand/genericName/fibre and on unset fields being left out.
        func json(_ value: some Encodable) -> [String: Any] {
            try! JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as! [String: Any]
        }
        let patch = json(IngredientInput(name: "Paneer", brand: nil, genericName: nil, isDefault: nil, kcal: 265, protein: 18, carbs: 3, fat: 20, fibre: nil))
        check(patch["brand"] is NSNull && patch["genericName"] is NSNull && patch["fibre"] is NSNull, "nulls sent to clear \(patch)")
        check(patch["isDefault"] == nil && patch["labelScanId"] == nil, "unset flags left out \(patch)")
        check(Set(json(EntryChange(category: .dinner)).keys) == ["category"], "only changed entry fields")
        let portion = json(EntryChange(portion: .fraction(0.5)))["portion"] as? [String: Double]
        check(portion == ["fraction": 0.5], "portion as {fraction} \(String(describing: portion))")

        // Label scan: nulls stay nulls (never guessed), warnings shown.
        let scan = try! JSONDecoder().decode(LabelScan.self, from: Data("""
        {"scanId":"s","basis":"per100g","ingredient":{"name":null,"brand":"Saffola","kcal":389,"protein":12.4,"carbs":66,"fat":7.6,"fibre":null},
         "sugar":1.2,"saturatedFat":null,"confidence":{"name":null,"brand":0.41,"kcal":0.97,"protein":0.95,"carbs":0.93,"fat":0.96,"fibre":null},
         "warnings":["carbs may include fibre"]}
        """.utf8))
        check(scan.ingredient.name == nil && scan.ingredient.fibre == nil && scan.confidence.brand == 0.41 && scan.warnings?.count == 1, "label scan")

        // Voice draft as the local backend answers it (preview entries have no id, mealId may be missing).
        let draft = try! JSONDecoder().decode(VoiceDraft.self, from: Data("""
        {"draftId":"d","status":"pending","transcript":"100 grams of paneer for lunch","question":null,
         "entries":[{"logDate":"2026-12-06","category":"lunch","kind":"ingredients","displayName":"Paneer","grams":100,
           "kcal":175,"protein":31,"carbs":4.5,"fat":5,"fibre":null,
           "items":[{"ingredientId":"g","grams":100,"kcal":175,"protein":31,"carbs":4.5,"fat":5,"fibre":null}]}]}
        """.utf8))
        check(draft.entries.first?.category == .lunch && draft.entries.first?.mealId == nil && draft.entries.first?.items.count == 1, "voice draft")

        // Meal body: notes left out when nil, items as {ingredientId, grams}.
        let mealBody = json(MealInput(name: "Dal", notes: nil, items: [GramsItem(ingredientId: "g", grams: 120)]))
        check(mealBody["notes"] == nil && (mealBody["items"] as? [[String: Any]])?.first?["grams"] as? Double == 120, "meal body \(mealBody)")

        // Meal builder / ingredients mode: grams gate Save; totals are per-100 g × grams / 100; fibre stays unknown.
        let paneer = Ingredient(id: "p", name: "Paneer", brand: nil, genericName: nil, isDefault: false, kcal: 200, protein: 20,
                                carbs: 4, fat: 10, fibre: nil, source: "manual", labelScanId: nil, archivedAt: nil, createdAt: 0, updatedAt: 0)
        check([FoodIngredientLine(ingredient: paneer, grams: "")].items == nil && [FoodIngredientLine(ingredient: paneer, grams: "0")].items == nil, "no grams, no save")
        let lines = [FoodIngredientLine(ingredient: paneer, grams: "150"), FoodIngredientLine(ingredient: paneer, grams: "50,5")]
        check(lines.items == [GramsItem(ingredientId: "p", grams: 150), GramsItem(ingredientId: "p", grams: 50.5)], "items \(String(describing: lines.items))")
        check(lines.totals.kcal == 401 && lines.totals.fibre == nil && lines.grams == 200.5, "totals \(lines.totals)")

        // Form numbers: comma decimals, no negatives; editable text keeps decimals and has no grouping.
        check(Food.decimal(" 12,5 ") == 12.5 && Food.decimal("-1") == nil && Food.decimal("") == nil && Food.decimal("abc") == nil, "decimal parsing")
        check(Food.editable(2000) == "2000" && Food.editable(30.25) == "30.25", "editable \(Food.editable(2000)) \(Food.editable(30.25))")

        // IST dates: 20:00 UTC on 5 Dec is already 6 Dec in India.
        let lateUTC = ISO8601DateFormatter().date(from: "2026-12-05T20:00:00Z")!
        check(Food.today(lateUTC) == "2026-12-06", "IST day \(Food.today(lateUTC))")
        check(Food.shift("2026-03-01", by: -1) == "2026-02-28", "month boundary")
        check(Food.title("2026-12-06", now: lateUTC) == "Today" && Food.title("2026-12-05", now: lateUTC) == "Yesterday", "titles")
        check(Food.title("2026-12-01", now: lateUTC) == "Tuesday", "weekday \(Food.title("2026-12-01", now: lateUTC))")
        check(Food.subtitle("2026-12-06", now: lateUTC) == "Sunday, 6 December", "today subtitle \(Food.subtitle("2026-12-06", now: lateUTC))")
        check(Food.subtitle("2025-12-01", now: lateUTC) == "1 December 2025", "other year")
        check(Food.number(1399) == "1,399" && Food.number(83.5, decimals: 1) == "83.5" && Food.number(170.0, decimals: 1) == "170", "numbers")

        print(failures == 0 ? "food model tests passed" : "\(failures) food model test(s) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
