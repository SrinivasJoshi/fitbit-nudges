import SwiftUI

/// Log a saved meal or loose ingredients. A sheet; Today reloads when it closes.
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
    @State private var byIngredients = false
    @State private var lines: [FoodIngredientLine] = []
    @State private var name = ""
    @State private var busy = false
    @State private var error: String?

    init(date: String, category: FoodCategory? = nil) {
        self.date = date; self.category = category
        _picked = State(initialValue: category ?? Self.byTime())
        _day = State(initialValue: Food.date(date) ?? Date())
        #if AIR_DIAGNOSTICS
        // --food-ingredients: start in ingredients mode (simulator screenshots).
        _byIngredients = State(initialValue: ProcessInfo.processInfo.arguments.contains("--food-ingredients"))
        #endif
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    // What you're adding decides everything below, so it comes first.
                    Picker("Add", selection: $byIngredients) { Text("Saved meal").tag(false); Text("Ingredients").tag(true) }
                        .pickerStyle(.segmented).controlSize(.large)
                    Picker("Meal", selection: $picked) {
                        ForEach(FoodCategory.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented).controlSize(.large)
                    DatePicker("For", selection: $day, in: ...Date(), displayedComponents: .date)
                        .environment(\.timeZone, Food.calendar.timeZone)
                }
                .listRowBackground(Tone.surface)
                if byIngredients { ingredients } else { meal }
                ErrorSection(error)
            }
            .contentMargins(.top, Space.xl, for: .scrollContent)
            .sheetChrome("Add food", cancel: { dismiss() },
                         save: SheetSave(enabled: canSave, busy: busy) { Task { await save() } })
            .task(id: query) { await search() }
        }
    }

    private var canSave: Bool {
        byIngredients ? !lines.isEmpty && lines.items != nil : fraction != nil && detail?.items.isEmpty == false
    }

    @ViewBuilder private var ingredients: some View {
        if !lines.isEmpty {
            Section { FoodIngredientRows(lines: $lines, showsSearch: false) }.listRowBackground(Tone.surface)
            Section("Total · \(lines.count) \(lines.count == 1 ? "item" : "items") · \(Food.number(lines.grams)) g") {
                FoodNutrientsRow(totals: lines.totals)
            }
            .listRowBackground(Tone.surface)
        }
        Section {
            TextField("Entry name", text: $name)
        } header: { Text("Name (optional)") } footer: { FoodHint("Left blank, it’s named from the items.") }
        .listRowBackground(Tone.surface)
        Section { FoodIngredientSearch(lines: $lines) }.listRowBackground(Tone.surface)
    }

    @ViewBuilder private var meal: some View {
        Section {
            TextField("Search your meals", text: $query).autocorrectionDisabled()
            ForEach(meals) { meal in
                Button { Task { await pick(meal) } } label: { MealRow(meal: meal, detail: detail?.id == meal.id ? detail : nil) }
            }
        }
        .listRowBackground(Tone.surface)
        if let detail {
            Section("Portion") { FoodPortionPicker(fraction: $fraction) }
                .listRowBackground(Tone.surface)
            if detail.items.isEmpty {
                Text("This meal has no ingredients, so it can’t be logged.").foregroundStyle(Tone.ink2).listRowBackground(Tone.surface)
            } else if let f = fraction {
                Section("Preview · \(Food.number(detail.rawGrams * f)) g") { FoodNutrientsRow(totals: detail.totals, fraction: f) }
                    .listRowBackground(Tone.surface)
            }
        }
    }

    /// IST: before 11 breakfast, before 16 lunch, before 19 snacks, else dinner.
    private static func byTime() -> FoodCategory {
        let hour = Food.calendar.component(.hour, from: Date())
        return hour < 11 ? .breakfast : hour < 16 ? .lunch : hour < 19 ? .snacks : .dinner
    }

    private func search() async {
        if !query.isEmpty { try? await Task.sleep(for: Motion.searchDebounce) }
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
        busy = true; defer { busy = false }
        do {
            if byIngredients {
                guard let items = lines.items else { return }
                let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
                _ = try await FoodAPI.logItems(date: Food.day(day), category: picked, items: items, name: title.isEmpty ? nil : title)
            } else {
                guard let detail, let f = fraction else { return }
                _ = try await FoodAPI.logMeal(date: Food.day(day), category: picked, mealId: detail.id, portion: .fraction(f))
            }
            dismiss()
        } catch { handle(error) }
    }

    private func handle(_ error: Error) { if let text = APIError.message(for: error) { self.error = text } }
}

/// The shared meal row, with a check on the picked one.
private struct MealRow: View {
    let meal: Meal, detail: MealDetail?
    var body: some View {
        HStack(spacing: Space.l) {
            FoodMealSummaryRow(meal: meal, detail: detail).frame(maxWidth: .infinity, alignment: .leading)
            if detail != nil { Image(systemName: "checkmark").foregroundStyle(Tone.moss) }
        }
        .frame(minHeight: Size.hit)
        .contentShape(Rectangle())
        .accessibilityAddTraits(detail != nil ? .isSelected : [])
    }
}
