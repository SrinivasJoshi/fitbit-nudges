import SwiftUI

/// Log a saved meal. A sheet; Today reloads when it closes.
struct FoodAddEntry: View {
    let date: String
    var category: FoodCategory? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var picked: FoodCategory
    @State private var day: Date
    @State private var query = ""
    @State private var meals: [Meal] = []
    @State private var detail: MealDetail?
    @State private var fraction: Double? = 1
    @State private var busy = false
    @State private var error: String?

    init(date: String, category: FoodCategory? = nil) {
        self.date = date; self.category = category
        _picked = State(initialValue: category ?? Self.byTime())
        _day = State(initialValue: Food.date(date) ?? Date())
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Meal", selection: $picked) {
                        ForEach(FoodCategory.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    DatePicker("For", selection: $day, in: ...Date(), displayedComponents: .date)
                        .environment(\.timeZone, Food.calendar.timeZone)
                }
                Section {
                    TextField("Search your meals", text: $query).autocorrectionDisabled()
                    ForEach(meals) { meal in
                        Button { Task { await pick(meal) } } label: { MealRow(meal: meal, detail: detail?.id == meal.id ? detail : nil) }
                    }
                }
                if let detail {
                    Section("Portion") { FoodPortionPicker(fraction: $fraction) }
                    .textCase(nil)
                    if detail.items.isEmpty {
                        Text("This meal has no ingredients, so it can’t be logged.").foregroundStyle(Tone.ink2)
                    } else if let f = fraction {
                        Section("Preview · \(Food.number(detail.rawGrams * f)) g") { Preview(totals: detail.totals, fraction: f) }
                            .textCase(nil)
                    }
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Tone.signal)
                }
            }
            .listRowBackground(Tone.surface)
            .surfaceRows()
            .navigationTitle("Add food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }
                        .disabled(busy || fraction == nil || detail?.items.isEmpty != false)
                }
            }
            .task(id: query) { await search() }
        }
    }

    /// IST: before 11 breakfast, before 16 lunch, before 19 snacks, else dinner.
    private static func byTime() -> FoodCategory {
        let hour = Food.calendar.component(.hour, from: Date())
        return hour < 11 ? .breakfast : hour < 16 ? .lunch : hour < 19 ? .snacks : .dinner
    }

    private func search() async {
        if !query.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
        guard !Task.isCancelled else { return }
        do {
            meals = try await FoodAPI.meals(matching: query)
            error = nil
            #if AIR_DIAGNOSTICS
            if detail == nil, ProcessInfo.processInfo.arguments.contains("--food-pick-meal"), let first = meals.first { query = first.name; await pick(first) }
            #endif
        } catch { handle(error) }
    }

    private func pick(_ meal: Meal) async {
        do { detail = try await FoodAPI.meal(meal.id); error = nil } catch { handle(error) }
    }

    private func save() async {
        guard let detail, let f = fraction else { return }
        busy = true; defer { busy = false }
        do {
            _ = try await FoodAPI.logMeal(date: Food.day(day), category: picked, mealId: detail.id, portion: .fraction(f))
            dismiss()
        } catch { handle(error) }
    }

    private func handle(_ error: Error) { if let text = APIError.message(for: error) { self.error = text } }
}

private struct MealRow: View {
    let meal: Meal, detail: MealDetail?
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(meal.name).foregroundStyle(Tone.ink)
                if let detail {
                    Text("\(detail.items.count) \(detail.items.count == 1 ? "ingredient" : "ingredients") · \(Food.number(detail.totals.kcal ?? 0)) kcal per meal")
                        .font(.subheadline).foregroundStyle(Tone.ink2)
                }
            }
            Spacer()
            if detail != nil { Image(systemName: "checkmark").foregroundStyle(Tone.moss) }
        }
    }
}

private struct Preview: View {
    let totals: NutrientTotals, fraction: Double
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
