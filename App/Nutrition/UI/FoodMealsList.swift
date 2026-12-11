import SwiftUI

/// Library: saved meals with their totals, loaded once and searched on the phone. Lives inside FoodLibraryScreen's NavigationStack.
struct FoodMealsList: View {
    @State private var query = ""
    @State private var all: [Meal]?
    @State private var details: [String: MealDetail] = [:]
    @State private var error: String?
    @State private var autoOpen: Meal?
    @State private var creating = false
    @State private var speaking = false
    @State private var spoken: MealVoiceResult?   // set by the speak sheet; the builder opens once it has closed
    @State private var building: MealVoiceResult?

    private var meals: [Meal]? { all?.filter { Food.matches(query, $0.name) } }

    var body: some View {
        List {
            FoodSearchField(prompt: "Search meals", text: $query)
            if meals != nil { ErrorSection(error) }
            if let meals {
                if meals.isEmpty {
                    ContentUnavailableView {
                        Label(query.isEmpty ? "No meals yet" : "No matches", systemImage: "fork.knife")
                    } description: {
                        Text(query.isEmpty ? "Saved meals show up here." : "Try another name.")
                    }
                    .listRowBackground(Color.clear)
                }
                ForEach(meals) { meal in
                    NavigationLink(value: meal) { FoodMealSummaryRow(meal: meal, detail: details[meal.id]) }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button("Archive", systemImage: "archivebox", role: .destructive) { Task { await archive(meal) } }
                        }
                }
                .listRowBackground(Tone.surface)
            } else if let error {
                LoadFailedRow(title: "Couldn’t load meals", error: error) { reload() }
            } else {
                LoadingRow()
            }
        }
        .surfaceRows()
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await load() }
        .task { await load() }
        .navigationDestination(for: Meal.self) { MealDetailScreen(meal: $0, changed: reload) }
        .floatingButtons {
            HStack(spacing: Space.m) {
                Button { creating = true } label: { FoodBarPill(title: "Add manually", symbol: "plus", filled: false) }
                    .buttonStyle(PressStyle())
                Button { speaking = true } label: { FoodBarPill(title: "Speak", symbol: "mic.fill", filled: true) }
                    .buttonStyle(PressStyle())
            }
        }
        .sheet(isPresented: $creating) { FoodMealBuilder(original: nil, saved: reload) }
        .sheet(isPresented: $speaking, onDismiss: { building = spoken; spoken = nil }) { FoodMealVoiceScreen { spoken = $0 } }
        .sheet(item: $building) { FoodMealBuilder(original: nil, draft: $0, saved: reload) }
        #if AIR_DIAGNOSTICS
        // --food-open meal-detail | meal-edit | meal-new: push the first meal (and edit it) or open the builder without a tap.
        .onChange(of: all) {
            switch FoodAPI.debugOpen {
            case "meal-detail", "meal-edit": if autoOpen == nil { autoOpen = all?.first }
            case "meal-new": if !creating { creating = true }
            default: break
            }
        }
        .navigationDestination(item: $autoOpen) { MealDetailScreen(meal: $0, changed: reload) }
        #endif
    }

    private func reload() { Task { await load() } }

    private func load() async {
        // Details first, then both at once, so rows never paint name-only and grow.
        do {
            let fresh = try await FoodAPI.meals()
            details = await FoodAPI.mealDetails(fresh); all = fresh; error = nil
        } catch { show(error) }
    }

    private func archive(_ meal: Meal) async {
        do { _ = try await FoodAPI.archiveMeal(meal.id); await load() } catch { show(error) }
    }

    private func show(_ error: Error) { if let text = APIError.message(for: error) { self.error = text } }
}

/// Ingredients with grams, then whole recipe and per 100 g side by side; Edit opens the builder. Pops once the meal is archived.
private struct MealDetailScreen: View {
    let meal: Meal
    let changed: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var detail: MealDetail?
    @State private var error: String?
    @State private var editing = false

    var body: some View {
        List {
            if let detail {
                Section {
                    if detail.items.isEmpty { Text("No ingredients").foregroundStyle(Tone.ink2) }
                    ForEach(detail.items) { item in
                        LabeledContent(item.ingredient.name, value: "\(Food.number(item.grams)) g")
                    }
                } header: { header("Ingredients") }
                .listRowBackground(Tone.surface)
                Section { nutrients(detail) } header: { header("Nutrition") }
                    .listRowBackground(Tone.surface)
                if let notes = detail.notes, !notes.isEmpty {
                    Section { Text(notes).foregroundStyle(Tone.ink) } header: { header("Notes") }
                        .listRowBackground(Tone.surface)
                }
            } else if let error {
                LoadFailedRow(title: "Couldn’t load this meal", error: error) { Task { await load() } }
            } else {
                LoadingRow()
            }
        }
        .surfaceRows()
        .navigationTitle(detail?.name ?? meal.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Edit") { editing = true }.disabled(detail == nil) } }
        .sheet(isPresented: $editing, onDismiss: { Task { await load() } }) { FoodMealBuilder(original: detail, saved: changed) }
        .refreshable { await load() }
        .task {
            await load()
            #if AIR_DIAGNOSTICS
            editing = FoodAPI.debugOpen == "meal-edit"
            #endif
        }
    }

    private func load() async {
        do {
            detail = try await FoodAPI.meal(meal.id); error = nil
            if detail?.archivedAt != nil { dismiss() }
        }
        catch { if let text = APIError.message(for: error) { self.error = text } }
    }

    private func header(_ text: String) -> some View { Text(text) }

    /// Column titles, then one row per nutrient: whole recipe, and per 100 g when known.
    @ViewBuilder private func nutrients(_ d: MealDetail) -> some View {
        let whole = d.totals, per100 = d.per100g
        HStack {
            Spacer()
            columns(Text("Whole · \(Food.number(d.rawGrams)) g"), per100.map { _ in Text("Per 100 g") })
                .font(.footnote).foregroundStyle(Tone.ink2)
        }
        row("Calories", whole.kcal, per100?.kcal, kcal: true)
        row("Protein", whole.protein, per100?.protein)
        row("Carbs", whole.carbs, per100?.carbs)
        row("Fat", whole.fat, per100?.fat)
        row("Fibre", whole.fibre, per100?.fibre)
    }

    private func row(_ title: String, _ whole: Double?, _ per100: Double??, kcal: Bool = false) -> some View {
        func text(_ v: Double?) -> Text { Text(v.map { kcal ? "\(Food.number($0)) kcal" : "\(Food.grams($0)) g" } ?? "–") }
        return LabeledContent(title) { columns(text(whole), per100.map(text)).foregroundStyle(Tone.ink) }.monospacedDigit()
    }

    /// Right-aligned, fixed-width columns so every row's values line up.
    private func columns(_ first: Text, _ second: Text?) -> some View {
        HStack(spacing: Space.xl) {
            first.frame(minWidth: Size.numberField, alignment: .trailing)
            if let second { second.frame(width: Size.numberField, alignment: .trailing) }
        }
        .lineLimit(1)
    }
}
