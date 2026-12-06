import SwiftUI

/// New or edit ingredient (per 100 g). Calls saved after a successful save or archive.
struct FoodIngredientForm: View {
    let original: Ingredient?
    var saved: (Ingredient) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @State private var loaded: Ingredient?
    @State private var name = ""
    @State private var brand = ""
    @State private var generic = ""
    @State private var isDefault = false
    @State private var kcal = ""
    @State private var protein = ""
    @State private var carbs = ""
    @State private var fat = ""
    @State private var fibre = ""
    @State private var busy = false
    @State private var error: String?
    @State private var confirmingArchive = false

    private var editing: Ingredient? { original ?? loaded }
    private var genericName: String? { trimmed(generic)?.lowercased() }
    private var macros: [Double]? {
        let values = [kcal, protein, carbs, fat].compactMap(Food.decimal)
        return values.count == 4 ? values : nil
    }
    private var fibreValue: Double?? {   // .some(nil) = empty (unknown), nil = invalid
        guard trimmed(fibre) != nil else { return .some(nil) }
        return Food.decimal(fibre).map { .some($0) }
    }
    private var valid: Bool { trimmed(name) != nil && macros != nil && fibreValue != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    text("Name", $name, placeholder: "Required")
                    text("Brand", $brand)
                    text("Generic name", $generic, placeholder: "e.g. paneer").textInputAutocapitalization(.never)
                    if let genericName {
                        Toggle(isOn: $isDefault) {
                            Text("Default for “\(genericName)”")
                            Text("Saying “\(genericName)” by voice picks this one.")
                        }
                        .tint(Tone.moss)
                    }
                } header: { Text("Details").textCase(nil) }
                .listRowBackground(Tone.surface)

                Section {
                    field("Calories", "kcal", $kcal)
                    field("Protein", "g", $protein)
                    field("Carbs", "g", $carbs)
                    field("Fat", "g", $fat)
                    field("Fibre", "g", $fibre, placeholder: "Unknown")
                } header: { Text("Per 100 g").textCase(nil) }
                .listRowBackground(Tone.surface)

                if let error {
                    Section { Text(error).foregroundStyle(.red) }.listRowBackground(Tone.surface)
                }

                if editing != nil {
                    Section {
                        Button("Archive ingredient", role: .destructive) { confirmingArchive = true }.disabled(busy)
                    } footer: { Text("Meals using it keep working. Past logs never change.") }
                    .listRowBackground(Tone.surface)
                }
            }
            .surfaceRows()
            .navigationTitle(editing == nil ? "New ingredient" : "Ingredient")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else { Button("Save") { Task { await save() } }.disabled(!valid) }
                }
            }
            .confirmationDialog("Archive this ingredient?", isPresented: $confirmingArchive, titleVisibility: .visible) {
                Button("Archive", role: .destructive) { Task { await archive() } }
            } message: { Text("It leaves search. Meals using it keep working.") }
            .onAppear { if let original { fill(original) } }
            #if AIR_DIAGNOSTICS
            // --food-edit-first: edit mode on the first ingredient, for simulator screenshots.
            .task {
                guard original == nil, loaded == nil, ProcessInfo.processInfo.arguments.contains("--food-edit-first"),
                      let first = try? await FoodAPI.ingredients().first else { return }
                loaded = first; fill(first)
            }
            #endif
        }
    }

    private func text(_ label: String, _ text: Binding<String>, placeholder: String = "Optional") -> some View {
        LabeledContent(label) { TextField(placeholder, text: text).multilineTextAlignment(.trailing) }
    }

    private func field(_ label: String, _ unit: String, _ text: Binding<String>, placeholder: String = "0") -> some View {
        LabeledContent(label) {
            HStack(spacing: 6) {
                TextField(placeholder, text: text).keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit()
                Text(unit).foregroundStyle(Tone.ink2).frame(width: 40, alignment: .leading)
            }
        }
    }

    private func trimmed(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? nil : t
    }
    private func text(_ v: Double?) -> String { v.map(Food.editable) ?? "" }

    private func fill(_ i: Ingredient) {
        name = i.name; brand = i.brand ?? ""; generic = i.genericName ?? ""; isDefault = i.isDefault
        kcal = text(i.kcal); protein = text(i.protein); carbs = text(i.carbs); fat = text(i.fat); fibre = text(i.fibre)
    }

    private func save() async {
        guard let name = trimmed(name), let m = macros, let fibre = fibreValue else { return }
        let wantsDefault = genericName != nil && isDefault
        var input = IngredientInput(name: name, brand: trimmed(brand), genericName: genericName, isDefault: nil,
                                    kcal: m[0], protein: m[1], carbs: m[2], fat: m[3], fibre: fibre)
        busy = true; error = nil
        defer { busy = false }
        do {
            var result: Ingredient
            if let editing {
                result = try await FoodAPI.updateIngredient(editing.id, input)
                // PATCH clears isDefault when genericName changes, so re-apply.
                if wantsDefault && !result.isDefault { result = try await FoodAPI.makeDefault(editing.id) }
            } else {
                input.isDefault = wantsDefault
                result = try await FoodAPI.createIngredient(input)
            }
            saved(result); dismiss()
        } catch { self.error = APIError.message(for: error) }
    }

    private func archive() async {
        guard let editing else { return }
        busy = true; error = nil
        defer { busy = false }
        do { saved(try await FoodAPI.archiveIngredient(editing.id)); dismiss() }
        catch { self.error = APIError.message(for: error) }
    }
}
