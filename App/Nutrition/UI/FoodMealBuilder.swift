import SwiftUI

/// Create (original nil) or edit a saved meal. Calls saved after a save or archive.
/// draft: a spoken recipe to start from. The totals stay pinned at the top; search and Save sit at the bottom, within thumb reach.
struct FoodMealBuilder: View {
    let original: MealDetail?
    var draft: MealVoiceResult?
    var saved: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var notes: String
    @State private var lines: [FoodIngredientLine]
    @State private var busy = false
    @State private var error: String?
    @State private var confirmingArchive = false

    init(original: MealDetail?, draft: MealVoiceResult? = nil, saved: @escaping () -> Void = {}) {
        self.original = original; self.draft = draft; self.saved = saved
        _name = State(initialValue: original?.name ?? draft?.name ?? "")
        _notes = State(initialValue: original?.notes ?? "")
        _lines = State(initialValue: original?.items.map { FoodIngredientLine(ingredient: $0.ingredient, grams: Food.editable($0.grams)) } ?? draft?.lines ?? [])
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSave: Bool { !trimmedName.isEmpty && lines.items != nil && !lines.isEmpty }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Meal name", text: $name)
                    TextField("Notes (optional)", text: $notes, axis: .vertical)
                }
                .listRowBackground(Tone.surface)
                if let notice = draft?.notice {
                    Section { Label(notice, systemImage: "info.circle").font(.subheadline).foregroundStyle(Tone.ink2) }
                        .listRowBackground(Tone.surface)
                }
                Section {
                    if lines.isEmpty { Text("Search below to add ingredients, then type their grams.").foregroundStyle(Tone.ink2) }
                    FoodIngredientRows(lines: $lines, showsSearch: false)
                } header: { Text("Ingredients, raw grams") }
                    .listRowBackground(Tone.surface)
                ErrorSection(error)
                if original != nil {
                    Section {
                        Button("Archive meal", role: .destructive) { confirmingArchive = true }.disabled(busy)
                    } header: { Text("Edits apply to future logs only. Past entries keep their values.") }
                    .listRowBackground(Tone.surface)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .sheetChrome(original == nil ? "New meal" : "Edit meal", cancel: { dismiss() })
            .safeAreaInset(edge: .top, spacing: 0) { totals }
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
            .confirmationDialog("Archive this meal?", isPresented: $confirmingArchive, titleVisibility: .visible) {
                Button("Archive", role: .destructive) { Task { await archive() } }
            } message: { Text("It leaves search. Past logs never change.") }
        }
    }

    /// Whole recipe, live as ingredients and grams change.
    private var totals: some View {
        let grams = lines.grams, sums = lines.totals
        return VStack(alignment: .leading, spacing: Space.s) {
            FoodNutrientsRow(totals: sums)
            Text(grams > 0 ? "Whole recipe · \(Food.number(grams)) g raw · \(Food.number((sums.kcal ?? 0) * 100 / grams)) kcal per 100 g" : "Whole recipe · add ingredients")
                .font(.footnote).foregroundStyle(Tone.ink2)
        }
        .padding(.horizontal, Space.xxl).padding(.vertical, Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tone.surface)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var bottomBar: some View {
        VStack(spacing: Space.m) {
            FoodIngredientPicker(lines: $lines)
            PillButton(title: original == nil ? "Save meal" : "Save changes", prominent: true, busy: busy, fill: true) { Task { await save() } }
                .disabled(!canSave || busy)
        }
        .padding(.horizontal, Space.xxl).padding(.vertical, Space.l)
        .background(Tone.canvas)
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

/// A search capsule with its matches listed just above it (the bottom of the screen is where the thumb is). Tapping a match appends it.
private struct FoodIngredientPicker: View {
    @Binding var lines: [FoodIngredientLine]
    @State private var query = ""
    @State private var all: [Ingredient] = []
    @State private var error: String?

    private var results: [Ingredient] {
        guard !query.isEmpty else { return [] }
        let used = Set(lines.map(\.ingredient.id))
        return Array(all.filter { !used.contains($0.id) && Food.matches(query, $0.name, $0.brand, $0.genericName) }.prefix(4))
    }

    var body: some View {
        VStack(spacing: Space.m) {
            if !results.isEmpty {
                VStack(spacing: 0) {
                    ForEach(results) { item in
                        Button { lines.append(FoodIngredientLine(ingredient: item)); query = "" } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(item.name).foregroundStyle(Tone.ink).lineLimit(1)
                                    if let brand = item.brand { Text(brand).font(.footnote).foregroundStyle(Tone.ink2) }
                                }
                                Spacer()
                                Text("\(Food.number(item.kcal)) kcal/100 g").font(.subheadline).monospacedDigit().foregroundStyle(Tone.ink2)
                            }
                            .padding(.horizontal, Space.l).frame(minHeight: Size.hit).contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                        if item.id != results.last?.id { Divider() }
                    }
                }
                .background(Tone.surface, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
            }
            if let error { ErrorLabel(error) }
            HStack(spacing: Space.m) {
                Image(systemName: "plus.circle.fill").foregroundStyle(Tone.moss)
                TextField("Add an ingredient", text: $query).autocorrectionDisabled().submitLabel(.search)
                if !query.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly).foregroundStyle(Tone.ink3).buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Space.l).frame(minHeight: Size.hit)
            .background(Tone.surface, in: Capsule())
        }
        .task {
            do { all = try await FoodAPI.ingredients(); error = nil }
            catch { if let text = APIError.message(for: error) { self.error = text } }
            #if AIR_DIAGNOSTICS
            // --food-seed-items: start with three ingredients at 100 g, for screenshots without typing.
            if lines.isEmpty, ProcessInfo.processInfo.arguments.contains("--food-seed-items") {
                lines = all.prefix(3).map { FoodIngredientLine(ingredient: $0, grams: "100") }
            }
            #endif
        }
    }
}
