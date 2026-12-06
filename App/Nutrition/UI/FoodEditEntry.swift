import SwiftUI

/// Edit one log entry. A sheet; Today reloads when it closes.
struct FoodEditEntry: View {
    let entry: LogEntry
    @Environment(\.dismiss) private var dismiss
    @State private var fraction: Double?
    @State private var category: FoodCategory
    @State private var date: Date
    @State private var busy = false
    @State private var confirmingDelete = false
    @State private var error: String?

    init(entry: LogEntry) {
        self.entry = entry
        _fraction = State(initialValue: entry.portionFraction ?? 1)
        _category = State(initialValue: entry.category)
        _date = State(initialValue: Food.date(entry.logDate) ?? Date())
    }

    private var isMeal: Bool { entry.kind == "meal" }
    private var oldFraction: Double { entry.portionFraction ?? 1 }
    private var scale: Double { isMeal ? (fraction ?? oldFraction) / oldFraction : 1 }

    private var change: EntryChange {
        var c = EntryChange()
        if Food.day(date) != entry.logDate { c.date = Food.day(date) }
        if category != entry.category { c.category = category }
        if isMeal, let f = fraction, abs(f - oldFraction) > 0.0001 { c.portion = .fraction(f) }
        return c
    }

    var body: some View {
        NavigationStack {
            List {
              Group {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.displayName).font(.title3.weight(.semibold)).foregroundStyle(Tone.ink)
                        Text(subtitle).font(.subheadline).foregroundStyle(Tone.ink2)
                    }
                }
                if isMeal {
                    Section("Portion") { FoodPortionPicker(fraction: $fraction) }
                    .textCase(nil)
                }
                Section("Meal") {
                    Picker("Meal", selection: $category) {
                        ForEach(FoodCategory.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                .textCase(nil)
                Section {
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                        .environment(\.timeZone, Food.calendar.timeZone)
                }
                Section {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(Food.number(entry.kcal * scale)).font(.title).monospacedDigit().foregroundStyle(Tone.ink)
                            Text("kcal").font(.caption).foregroundStyle(Tone.ink2)
                        }
                        Spacer()
                        macro("P", entry.protein)
                        macro("C", entry.carbs)
                        macro("F", entry.fat)
                        if let fibre = entry.fibre { macro("Fibre", fibre) }
                    }
                    .accessibilityElement(children: .combine)
                } header: {
                    Text(entry.grams.map { "This entry · \(Food.number($0 * scale)) g" } ?? "This entry")
                } footer: {
                    FoodHint(isMeal ? "Portions rescale from what you logged. Later recipe edits never change this entry."
                                : "To change amounts, delete this entry and add it again.")
                }
                .textCase(nil)
                if let error {
                    Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Tone.signal) }
                }
                Section {
                    Button("Delete entry", role: .destructive) { confirmingDelete = true }
                        .frame(maxWidth: .infinity)
                        .disabled(busy)
                }
              }
              .listRowBackground(Tone.surface)
            }
            .surfaceRows()
            .navigationTitle("Edit entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { run { _ = try await FoodAPI.updateEntry(entry.id, change) } }
                        .disabled(busy || change == EntryChange() || (isMeal && fraction == nil))
                }
            }
            .confirmationDialog("Delete this entry?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete entry", role: .destructive) { run { try await FoodAPI.deleteEntry(entry.id) } }
            }
        }
    }

    private var subtitle: String {
        if isMeal { return entry.grams.map { "Saved meal · full meal is \(Food.number($0 / oldFraction)) g" } ?? "Saved meal" }
        let count = entry.items?.count ?? 0
        let items = count == 1 ? "1 item" : "\(count) items"
        return entry.grams.map { "\(items) · \(Food.number($0)) g" } ?? items
    }

    private func macro(_ letter: String, _ value: Double) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(Food.number(value * scale, decimals: 1)).monospacedDigit().foregroundStyle(Tone.ink)
            Text(letter).font(.caption).foregroundStyle(Tone.ink2)
        }
        .padding(.leading, 10)
    }

    private func run(_ action: @escaping () async throws -> Void) {
        busy = true; error = nil
        Task {
            do { try await action(); dismiss() } catch { self.error = APIError.message(for: error) }
            busy = false
        }
    }
}
