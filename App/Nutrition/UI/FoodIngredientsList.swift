import SwiftUI

/// Library: ingredients with search. Lives inside FoodLibraryScreen's NavigationStack.
struct FoodIngredientsList: View {
    @State private var query = ""
    @State private var items: [Ingredient]?
    @State private var error: String?
    @State private var editing: Ingredient?
    @State private var adding = false
    @State private var scanning: FoodScanSource?

    var body: some View {
        List {
            if let error, items != nil {
                Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Tone.signal) }
                    .listRowBackground(Tone.surface)
            }
            if let items {
                if items.isEmpty {
                    ContentUnavailableView {
                        Label(query.isEmpty ? "No ingredients yet" : "No matches", systemImage: "carrot")
                    } description: {
                        Text(query.isEmpty ? "Tap + to add one." : "Try another name or brand.")
                    }
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(items) { item in
                            Button { editing = item } label: { IngredientRow(item: item) }
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button("Archive", systemImage: "archivebox", role: .destructive) { Task { await archive(item) } }
                                }
                        }
                        .listRowBackground(Tone.surface)
                    } footer: {
                        Text("Archived ingredients are hidden from search.")
                    }
                }
            } else if let error {
                ContentUnavailableView {
                    Label("Couldn’t load ingredients", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    PillButton(title: "Retry", symbol: "arrow.clockwise") { Task { await load() } }
                }
                .listRowBackground(Color.clear)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 200).listRowBackground(Color.clear)
            }
        }
        .surfaceRows()
        .searchable(text: $query, prompt: "Search ingredients")
        .refreshable { await load() }
        .task(id: query) {
            if !query.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }
            guard !Task.isCancelled else { return }
            await load()
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Scan label", systemImage: "camera.viewfinder") { scanning = .camera }
                    Button("Choose from Photos", systemImage: "photo") { scanning = .photos }
                    Button("Enter manually", systemImage: "square.and.pencil") { adding = true }
                } label: {
                    Label("Add ingredient", systemImage: "plus")
                }
            }
        }
        .sheet(item: $editing, onDismiss: reload) { FoodIngredientForm(original: $0) }
        .sheet(isPresented: $adding, onDismiss: reload) { FoodIngredientForm(original: nil) }
        .sheet(item: $scanning, onDismiss: reload) { FoodLabelScan(source: $0) }
        #if AIR_DIAGNOSTICS
        .onChange(of: items) {
            switch FoodAPI.debugOpen {
            case "ingredient-new": if !adding { adding = true }
            case "ingredient-edit": if editing == nil { editing = items?.first }
            default: break
            }
        }
        #endif
    }

    private func reload() { Task { await load() } }

    private func load() async {
        let q = query
        do {
            let fresh = try await FoodAPI.ingredients(matching: q)
            guard q == query else { return }
            items = fresh; error = nil
        } catch { show(error) }
    }

    private func archive(_ item: Ingredient) async {
        do { _ = try await FoodAPI.archiveIngredient(item.id); await load() } catch { show(error) }
    }

    private func show(_ error: Error) { if let text = APIError.message(for: error) { self.error = text } }
}

/// Same look as Today's EntryRow: name and brand, macros, kcal per 100 g.
private struct IngredientRow: View {
    let item: Ingredient
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(item.name).lineLimit(1).foregroundStyle(Tone.ink)
                    if item.isDefault {
                        Text("Default").font(.caption.weight(.semibold)).foregroundStyle(Tone.moss)
                    }
                }
                if let brand = item.brand, !brand.isEmpty {
                    Text(brand).font(.subheadline).foregroundStyle(Tone.ink2).lineLimit(1)
                }
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    grams("P", item.protein)
                    grams("C", item.carbs)
                    grams("F", item.fat)
                }
                .font(.subheadline)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 0) {
                Text(Food.number(item.kcal)).monospacedDigit().foregroundStyle(Tone.ink)
                Text("kcal/100g").font(.caption).foregroundStyle(Tone.ink2)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func grams(_ letter: String, _ value: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(letter).font(.caption.weight(.bold)).foregroundStyle(Tone.ink2)
            (Text(Food.number(value, decimals: 1)).foregroundStyle(Tone.ink) + Text("g").foregroundStyle(Tone.ink2)).monospacedDigit()
        }
        .lineLimit(1)
    }
}
