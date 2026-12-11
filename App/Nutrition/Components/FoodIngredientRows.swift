import SwiftUI

/// Rows of ingredients with editable grams, then (unless showsSearch is false) a search field that adds more. Put it inside a List section.
struct FoodIngredientRows: View {
    @Binding var lines: [FoodIngredientLine]
    var showsSearch = true

    var body: some View {
        ForEach($lines) { $line in
            HStack {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(line.ingredient.name).foregroundStyle(Tone.ink)
                    Text(detail(line)).font(.subheadline).foregroundStyle(Tone.ink2)
                }
                Spacer()
                FoodNumberField(text: $line.grams, unit: "g").accessibilityLabel("Grams of \(line.ingredient.name)")
            }
        }
        .onDelete { lines.remove(atOffsets: $0) }
        if showsSearch { FoodIngredientSearch(lines: $lines) }
    }

    /// "Milky Mist · 205 kcal" for the typed grams, or per 100 g until grams are typed.
    private func detail(_ line: FoodIngredientLine) -> String {
        let kcal = line.amount.map { "\(Food.number(line.ingredient.kcal * $0 / 100)) kcal" } ?? "\(Food.number(line.ingredient.kcal)) kcal/100g"
        return [line.ingredient.brand, kcal].compactMap { $0 }.joined(separator: " · ")
    }
}

/// A search field and its matches; tapping one appends it to lines. Put it inside a List section.
struct FoodIngredientSearch: View {
    @Binding var lines: [FoodIngredientLine]
    @State private var query = ""
    @State private var results: [Ingredient] = []
    @State private var error: String?

    var body: some View {
        Label {
            TextField("Add an ingredient", text: $query).autocorrectionDisabled()
        } icon: { Image(systemName: "plus.circle.fill").foregroundStyle(Tone.moss) }
        .task(id: query) { await search() }
        #if AIR_DIAGNOSTICS
        // --food-seed-items: start with three ingredients at 100 g, for screenshots without typing.
        .task {
            guard lines.isEmpty, ProcessInfo.processInfo.arguments.contains("--food-seed-items"),
                  let all = try? await FoodAPI.ingredients() else { return }
            lines = all.prefix(3).map { FoodIngredientLine(ingredient: $0, grams: "100") }
        }
        #endif
        ForEach(results) { item in
            Button { lines.append(FoodIngredientLine(ingredient: item)); query = "" } label: {
                LabeledContent {
                    Text("\(Food.number(item.kcal)) kcal/100g").monospacedDigit()
                } label: {
                    Text(item.name).foregroundStyle(Tone.ink)
                    if let brand = item.brand { Text(brand) }
                }
            }
        }
        if let error { ErrorLabel(error) }
    }

    private func search() async {
        guard !query.isEmpty else { results = []; return }
        try? await Task.sleep(for: Motion.searchDebounce)
        guard !Task.isCancelled else { return }
        do { results = Array(try await FoodAPI.ingredients(matching: query).prefix(8)); error = nil }
        catch { if let text = APIError.message(for: error) { self.error = text } }
    }
}

/// kcal, then P · C · F · Fibre, all × fraction. "–" for an unknown value.
struct FoodNutrientsRow: View {
    let totals: NutrientTotals
    var fraction = 1.0
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.l) {
            StatStack(value: Food.number((totals.kcal ?? 0) * fraction), caption: "kcal", valueFont: .title2)
            Spacer()
            value("P", totals.protein); value("C", totals.carbs); value("F", totals.fat); value("Fibre", totals.fibre)
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }
    private func value(_ title: String, _ v: Double?) -> some View {
        StatStack(value: v.map { "\(Food.number($0 * fraction, decimals: 1)) g" } ?? "–", caption: title, captionFont: .caption.weight(.bold))
    }
}

/// Name on top, then an optional moss note and P · C · F; kcal on the right. Today, Library and Voice list rows.
struct FoodMacroRow<Title: View>: View {
    var note: String? = nil
    let protein: Double?, carbs: Double?, fat: Double?, kcal: Double
    var unit = "kcal", decimals = 0
    var small = false   // footnote, for a long note
    @ViewBuilder var title: Title

    var body: some View {
        HStack(spacing: Space.l) {
            VStack(alignment: .leading, spacing: Space.xs) {
                title.lineLimit(1).foregroundStyle(Tone.ink)
                HStack(alignment: .firstTextBaseline, spacing: small ? Space.m : Space.l) {
                    if let note { Text(note).foregroundStyle(Tone.moss).lineLimit(1).layoutPriority(1) }
                    grams("P", protein); grams("C", carbs); grams("F", fat)
                }
                .font(small ? .footnote : .subheadline)
            }
            Spacer(minLength: Space.m)
            StatStack(value: Food.number(kcal), caption: unit, alignment: .trailing)
        }
        .padding(.vertical, Space.xxs)
        .accessibilityElement(children: .combine)
    }

    private func grams(_ letter: String, _ value: Double?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            Text(letter).font(.caption.weight(.bold)).foregroundStyle(Tone.ink2)
            (Text(Food.number(value ?? 0, decimals: decimals)).foregroundStyle(Tone.ink) + Text("g").foregroundStyle(Tone.ink2)).monospacedDigit()
        }
        .lineLimit(1).minimumScaleFactor(0.8)
    }
}

/// A saved meal: name, then "5 items · 405 g", P/C/F and kcal once its detail is known; just the name until then.
struct FoodMealSummaryRow: View {
    let meal: Meal
    let detail: MealDetail?
    var body: some View {
        if let detail {
            FoodMacroRow(note: "\(detail.items.count) \(detail.items.count == 1 ? "item" : "items") · \(Food.number(detail.rawGrams)) g",
                         protein: detail.totals.protein, carbs: detail.totals.carbs, fat: detail.totals.fat,
                         kcal: detail.totals.kcal ?? 0, small: true) { Text(meal.name) }
        } else {
            Text(meal.name).lineLimit(1).foregroundStyle(Tone.ink).padding(.vertical, Space.xxs)
        }
    }
}

/// A decimal-pad number in a sunken box with its unit after it. The box is 44 pt tall so it's easy to hit.
struct FoodNumberField: View {
    @Binding var text: String
    var unit: String
    var placeholder = "0"
    var body: some View {
        HStack(spacing: Space.s) {
            TextField(placeholder, text: $text).keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit()
                .padding(.horizontal, Space.l)
                .frame(width: Size.numberField, height: Size.hit)
                .background(Tone.sunken, in: RoundedRectangle(cornerRadius: Radius.field / 2, style: .continuous))
            Text(unit).foregroundStyle(Tone.ink2)
        }
    }
}
