import SwiftUI

/// Rows of ingredients with editable grams, then a search field that adds more. Put it inside a List section.
struct FoodIngredientRows: View {
    @Binding var lines: [FoodIngredientLine]
    @State private var query = ""
    @State private var results: [Ingredient] = []
    @State private var error: String?

    var body: some View {
        ForEach($lines) { $line in
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(line.ingredient.name).foregroundStyle(Tone.ink)
                    Text(detail(line)).font(.subheadline).foregroundStyle(Tone.ink2)
                }
                Spacer()
                TextField("0", text: $line.grams).keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit()
                    .frame(width: 72).accessibilityLabel("Grams of \(line.ingredient.name)")
                Text("g").foregroundStyle(Tone.ink2)
            }
        }
        .onDelete { lines.remove(atOffsets: $0) }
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
        if let error { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Tone.signal) }
    }

    /// "Milky Mist · 205 kcal" for the typed grams, or per 100 g until grams are typed.
    private func detail(_ line: FoodIngredientLine) -> String {
        let kcal = line.amount.map { "\(Food.number(line.ingredient.kcal * $0 / 100)) kcal" } ?? "\(Food.number(line.ingredient.kcal)) kcal/100g"
        return [line.ingredient.brand, kcal].compactMap { $0 }.joined(separator: " · ")
    }

    private func search() async {
        guard !query.isEmpty else { results = []; return }
        try? await Task.sleep(for: .milliseconds(250))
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
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Food.number((totals.kcal ?? 0) * fraction)).font(.title2).foregroundStyle(Tone.ink)
                Text("kcal").font(.caption).foregroundStyle(Tone.ink2)
            }
            Spacer()
            value("P", totals.protein); value("C", totals.carbs); value("F", totals.fat); value("Fibre", totals.fibre)
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }
    private func value(_ title: String, _ v: Double?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(v.map { "\(Food.number($0 * fraction, decimals: 1)) g" } ?? "–").foregroundStyle(Tone.ink)
            Text(title).font(.caption.weight(.bold)).foregroundStyle(Tone.ink2)
        }
    }
}
