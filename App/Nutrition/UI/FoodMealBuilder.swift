import SwiftUI

/// Create (original nil) or edit a saved meal. Calls saved after a save or archive.
struct FoodMealBuilder: View {
    let original: MealDetail?
    var saved: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var notes: String
    @State private var lines: [FoodIngredientLine]
    @State private var busy = false
    @State private var error: String?
    @State private var confirmingArchive = false

    init(original: MealDetail?, saved: @escaping () -> Void = {}) {
        self.original = original; self.saved = saved
        _name = State(initialValue: original?.name ?? "")
        _notes = State(initialValue: original?.notes ?? "")
        _lines = State(initialValue: original?.items.map { FoodIngredientLine(ingredient: $0.ingredient, grams: Food.editable($0.grams)) } ?? [])
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Meal name", text: $name)
                    TextField("Notes (optional)", text: $notes, axis: .vertical)
                }
                .listRowBackground(Tone.surface)
                Section { FoodIngredientRows(lines: $lines) } header: { Text("Ingredients, raw").textCase(nil) }
                    .listRowBackground(Tone.surface)
                if !lines.isEmpty {
                    let grams = lines.grams, totals = lines.totals
                    Section { FoodNutrientsRow(totals: totals) } header: { Text("Full recipe · \(Food.number(grams)) g raw").textCase(nil) }
                        .listRowBackground(Tone.surface)
                    if grams > 0 {
                        Section { FoodNutrientsRow(totals: totals, fraction: 100 / grams) } header: { Text("Per 100 g").textCase(nil) }
                            .listRowBackground(Tone.surface)
                    }
                }
                if let error { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Tone.signal).listRowBackground(Tone.surface) }
                if original != nil {
                    Section {
                        Button("Archive meal", role: .destructive) { confirmingArchive = true }.disabled(busy)
                    } header: { Text("Edits apply to future logs only. Past entries keep their values.").textCase(nil) }
                    .listRowBackground(Tone.surface)
                }
            }
            .surfaceRows()
            .navigationTitle(original == nil ? "New meal" : "Edit meal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else {
                        Button("Save") { Task { await save() } }.disabled(trimmedName.isEmpty || lines.items == nil)
                    }
                }
            }
            .confirmationDialog("Archive this meal?", isPresented: $confirmingArchive, titleVisibility: .visible) {
                Button("Archive", role: .destructive) { Task { await archive() } }
            } message: { Text("It leaves search. Past logs never change.") }
        }
    }

    private func save() async {
        guard let items = lines.items else { return }
        let note = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let input = MealInput(name: trimmedName, notes: note.isEmpty ? nil : note, items: items)
        await run {
            if let original { _ = try await FoodAPI.updateMeal(original.id, input) } else { _ = try await FoodAPI.createMeal(input) }
        }
    }

    private func archive() async {
        guard let original else { return }
        await run { _ = try await FoodAPI.archiveMeal(original.id) }
    }

    private func run(_ call: () async throws -> Void) async {
        busy = true; error = nil
        defer { busy = false }
        do { try await call(); saved(); dismiss() }
        catch { self.error = APIError.message(for: error) }
    }
}
