import SwiftUI

/// Daily targets and sign-out. Opened from the gear on Today.
struct FoodSettingsScreen: View {
    let session: FoodSession
    @Environment(\.dismiss) private var dismiss
    @State private var fields = ["", "", "", ""]   // kcal, protein, carbs, fat
    @State private var fibre = ""
    @State private var tracksFibre = false
    @State private var saved: FoodTarget?
    @State private var loading = true
    @State private var busy = false
    @State private var error: String?
    @State private var confirmLogout = false
    @State private var showingNudges = false

    private static let rows = [("Calories", "kcal"), ("Protein", "g"), ("Carbs", "g"), ("Fat", "g")]

    /// nil while any field is empty or not a number.
    private var target: FoodTarget? {
        let values = fields.compactMap(Food.decimal)
        guard values.count == 4 else { return nil }
        var fibreValue: Double?
        if tracksFibre { guard let f = Food.decimal(fibre) else { return nil }; fibreValue = f }
        return FoodTarget(effectiveFrom: Food.today(), kcal: values[0], protein: values[1], carbs: values[2], fat: values[3], fibre: fibreValue)
    }

    private var changed: Bool {
        guard let target else { return false }
        guard var old = saved else { return true }
        old.effectiveFrom = target.effectiveFrom
        return old != target
    }

    var body: some View {
        NavigationStack {
            Form {
                if let error {
                    Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Tone.signal) }
                        .listRowBackground(Tone.surface)
                }
                Section {
                    ForEach(Self.rows.indices, id: \.self) { i in
                        field(Self.rows[i].0, unit: Self.rows[i].1, text: $fields[i])
                    }
                    Toggle("Track fibre target", isOn: $tracksFibre)
                    if tracksFibre { field("Fibre", unit: "g", text: $fibre) }
                } header: { Text("Daily targets").textCase(nil) } footer: {
                    FoodHint("Changes apply from today. Past days keep the targets they had.")
                }
                .listRowBackground(Tone.surface)
                .disabled(loading)

                Section {
                    LabeledContent("Status", value: "Signed in on this iPhone")
                    Button("Log out", role: .destructive) { confirmLogout = true }
                        .confirmationDialog("Log out of Air Nutrition?", isPresented: $confirmLogout, titleVisibility: .visible) {
                            Button("Log out", role: .destructive) {
                                Task { try? await FoodAPI.logout(); session.expired() }
                            }
                        }
                } header: { Text("Account").textCase(nil) } footer: {
                    FoodHint("Logging in on another device signs this iPhone out.")
                }
                .listRowBackground(Tone.surface)

                Section {
                    // SettingsScreen has its own NavigationStack and Done button, so it's a sheet, not a push.
                    Button("Nudges settings") { showingNudges = true }
                }
                .listRowBackground(Tone.surface)
            }
            .surfaceRows()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else { Button("Save") { Task { await save() } }.disabled(!changed) }
                }
            }
            .sheet(isPresented: $showingNudges) { SettingsScreen() }
            .task {
                await load()
                #if AIR_DIAGNOSTICS
                if ProcessInfo.processInfo.arguments.contains("--food-nudges") { showingNudges = true }
                #endif
            }
        }
    }

    private func field(_ title: String, unit: String, text: Binding<String>) -> some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField("0", text: text).keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit()
                Text(unit).foregroundStyle(Tone.ink2)
            }
        }
    }

    private func load() async {
        defer { loading = false }
        do {
            guard let t = try await FoodAPI.target() else { return }
            saved = t
            fields = [t.kcal, t.protein, t.carbs, t.fat].map(Food.editable)
            if let f = t.fibre { tracksFibre = true; fibre = Food.editable(f) }
        } catch { handle(error) }
    }

    private func save() async {
        guard let target else { return }
        busy = true; defer { busy = false }
        do { saved = try await FoodAPI.setTarget(target); error = nil; dismiss() } catch { handle(error) }
    }

    private func handle(_ error: Error) { if let text = APIError.message(for: error) { self.error = text } }
}
