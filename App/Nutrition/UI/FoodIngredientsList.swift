import SwiftUI

/// Library: ingredients with search. Lives inside FoodLibraryScreen's NavigationStack.
struct FoodIngredientsList: View {
    @State private var query = ""
    @State private var items: [Ingredient]?
    @State private var error: String?
    @State private var editing: Ingredient?
    @State private var adding = false
    @State private var scanning: FoodScanSource?
    @State private var choosingPhoto = false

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
                        Text(query.isEmpty ? "Add one from a label photo or by hand." : "Try another name or brand.")
                    }
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(items) { item in
                            Button { editing = item } label: {
                                FoodMacroRow(protein: item.protein, carbs: item.carbs, fat: item.fat, kcal: item.kcal, unit: "kcal/100g", decimals: 1) {
                                    HStack(spacing: 6) {
                                        Text(item.name)
                                        if item.isDefault { Text("Default").font(.caption.weight(.semibold)).foregroundStyle(Tone.moss) }
                                    }
                                    if let brand = item.brand, !brand.isEmpty { Text(brand).font(.subheadline).foregroundStyle(Tone.ink2) }
                                }
                            }
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button("Archive", systemImage: "archivebox", role: .destructive) { Task { await archive(item) } }
                                }
                        }
                        .listRowBackground(Tone.surface)
                    } footer: {
                        FoodHint("Archived ingredients are hidden from search.")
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
        .floatingButtons(alignment: .center) {
            PillButton(title: "Label photo", symbol: "camera", prominent: true) { choosingPhoto = true }
            PillButton(title: "Enter manually", symbol: "square.and.pencil", prominent: true) { adding = true }
        }
        .confirmationDialog("Label photo", isPresented: $choosingPhoto) {
            Button("Take photo") { scanning = .camera }
            Button("Upload from Photos") { scanning = .photos }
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
