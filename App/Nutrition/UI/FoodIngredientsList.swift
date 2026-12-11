import SwiftUI

/// Library: ingredients, loaded once and searched on the phone. Lives inside FoodLibraryScreen's NavigationStack.
struct FoodIngredientsList: View {
    @State private var query = ""
    @State private var all: [Ingredient]?
    @State private var error: String?
    @State private var editing: Ingredient?
    @State private var adding = false
    @State private var scanning: FoodScanSource?
    @State private var choosingAdd = false

    private var items: [Ingredient]? { all?.filter { Food.matches(query, $0.name, $0.brand, $0.genericName) } }

    var body: some View {
        List {
            FoodSearchField(prompt: "Search ingredients", text: $query)
            if items != nil { ErrorSection(error) }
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
                                FoodMacroRow(protein: item.protein, carbs: item.carbs, fat: item.fat, kcal: item.kcal, unit: "kcal/100 g") {
                                    HStack(spacing: Space.s) {
                                        Text(item.name)
                                        if item.isDefault {
                                            Text("Default").font(.caption.weight(.semibold)).foregroundStyle(Tone.ink2)
                                                .padding(.horizontal, Space.s).padding(.vertical, Space.xxs).background(Tone.sunken, in: Capsule())
                                        }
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
                LoadFailedRow(title: "Couldn’t load ingredients", error: error) { reload() }
            } else {
                LoadingRow()
            }
        }
        .surfaceRows()
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await load() }
        .task { await load() }
        .floatingButtons {
            // The dialog hangs off the + so iOS opens it next to the button, not at the top of the list.
            FloatingAddButton(label: "Add ingredient") { choosingAdd = true }
                .confirmationDialog("Add ingredient", isPresented: $choosingAdd) {
                    Button("Take label photo") { scanning = .camera }
                    Button("Upload label photo") { scanning = .photos }
                    Button("Enter manually") { adding = true }
                }
        }
        .sheet(item: $editing, onDismiss: reload) { FoodIngredientForm(original: $0) }
        .sheet(isPresented: $adding, onDismiss: reload) { FoodIngredientForm(original: nil) }
        .sheet(item: $scanning, onDismiss: reload) { FoodLabelScan(source: $0) }
        #if AIR_DIAGNOSTICS
        .onChange(of: all) {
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
        do { all = try await FoodAPI.ingredients(); error = nil } catch { show(error) }
    }

    private func archive(_ item: Ingredient) async {
        do { _ = try await FoodAPI.archiveIngredient(item.id); await load() } catch { show(error) }
    }

    private func show(_ error: Error) { if let text = APIError.message(for: error) { self.error = text } }
}
