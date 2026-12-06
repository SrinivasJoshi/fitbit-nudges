import SwiftUI

/// Library: saved meals with search. Lives inside FoodLibraryScreen's NavigationStack.
struct FoodMealsList: View {
    @State private var query = ""
    @State private var meals: [Meal]?
    @State private var error: String?
    @State private var autoOpen: Meal?
    @State private var creating = false

    var body: some View {
        List {
            if let error, meals != nil {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Tone.signal)
                    .listRowBackground(Tone.surface)
            }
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
                    NavigationLink(value: meal) { MealRow(meal: meal) }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button("Archive", systemImage: "archivebox", role: .destructive) { Task { await archive(meal) } }
                        }
                }
                .listRowBackground(Tone.surface)
            } else if let error {
                ContentUnavailableView {
                    Label("Couldn’t load meals", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    PillButton(title: "Retry", symbol: "arrow.clockwise", busy: false) { Task { await load() } }
                }
                .listRowBackground(Color.clear)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 200).listRowBackground(Color.clear)
            }
        }
        .surfaceRows()
        .searchable(text: $query, prompt: "Search meals")
        .refreshable { await load() }
        .task(id: query) { await load() }
        .navigationDestination(for: Meal.self) { MealDetailScreen(meal: $0, changed: reload) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Button("New meal", systemImage: "plus") { creating = true } }
        }
        .sheet(isPresented: $creating) { FoodMealBuilder(original: nil, saved: reload) }
        #if AIR_DIAGNOSTICS
        // --food-open meal-detail | meal-edit | meal-new: push the first meal (and edit it) or open the builder without a tap.
        .onChange(of: meals) {
            switch FoodAPI.debugOpen {
            case "meal-detail", "meal-edit": if autoOpen == nil { autoOpen = meals?.first }
            case "meal-new": if !creating { creating = true }
            default: break
            }
        }
        .navigationDestination(item: $autoOpen) { MealDetailScreen(meal: $0, changed: reload) }
        #endif
    }

    private func reload() { Task { await load() } }

    private func load() async {
        do { meals = try await FoodAPI.meals(matching: query); error = nil } catch { show(error) }
    }

    private func archive(_ meal: Meal) async {
        do { _ = try await FoodAPI.archiveMeal(meal.id); await load() } catch { show(error) }
    }

    private func show(_ error: Error) { if let text = APIError.message(for: error) { self.error = text } }
}

/// Name, then "5 items · 405 g", P/C/F and kcal once the meal's detail loads.
// ponytail: one GET /meals/:id per visible row; add totals to GET /meals if the library grows large.
private struct MealRow: View {
    let meal: Meal
    @State private var detail: MealDetail?

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(meal.name).lineLimit(1).foregroundStyle(Tone.ink)
                if let detail {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(detail.items.count) \(detail.items.count == 1 ? "item" : "items") · \(Food.number(detail.rawGrams)) g")
                            .foregroundStyle(Tone.moss).lineLimit(1).layoutPriority(1)
                        grams("P", detail.totals.protein)
                        grams("C", detail.totals.carbs)
                        grams("F", detail.totals.fat)
                    }
                    .font(.footnote)
                }
            }
            Spacer(minLength: 8)
            if let detail {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(Food.number(detail.totals.kcal ?? 0)).monospacedDigit().foregroundStyle(Tone.ink)
                    Text("kcal").font(.caption).foregroundStyle(Tone.ink2)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .task(id: meal.updatedAt) { detail = try? await FoodAPI.meal(meal.id) }
    }

    private func grams(_ letter: String, _ value: Double?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(letter).font(.caption.weight(.bold)).foregroundStyle(Tone.ink2)
            (Text(Food.number(value ?? 0)).foregroundStyle(Tone.ink) + Text("g").foregroundStyle(Tone.ink2)).monospacedDigit()
        }
        .lineLimit(1).minimumScaleFactor(0.8)
    }
}

/// Ingredients with grams, recipe totals and per 100 g; Edit opens the builder. Pops once the meal is archived.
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
                Section {
                    nutrients(detail.totals)
                } header: { header("Whole recipe · \(Food.number(detail.rawGrams)) g") }
                if let per100 = detail.per100g {
                    Section { nutrients(per100) } header: { header("Per 100 g") }
                }
                if let notes = detail.notes, !notes.isEmpty {
                    Section { Text(notes).foregroundStyle(Tone.ink) } header: { header("Notes") }
                        .listRowBackground(Tone.surface)
                }
            } else if let error {
                ContentUnavailableView {
                    Label("Couldn’t load this meal", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    PillButton(title: "Retry", symbol: "arrow.clockwise", busy: false) { Task { await load() } }
                }
                .listRowBackground(Color.clear)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 200).listRowBackground(Color.clear)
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

    private func header(_ text: String) -> some View { Text(text).textCase(nil) }

    @ViewBuilder private func nutrients(_ n: NutrientTotals) -> some View {
        row("Calories", n.kcal, "kcal")
        row("Protein", n.protein, "g")
        row("Carbs", n.carbs, "g")
        row("Fat", n.fat, "g")
        row("Fibre", n.fibre, "g")
    }

    private func row(_ title: String, _ value: Double?, _ unit: String) -> some View {
        LabeledContent(title, value: value.map { "\(Food.number($0, decimals: 1)) \(unit)" } ?? "–")
            .monospacedDigit()
            .listRowBackground(Tone.surface)
    }
}
