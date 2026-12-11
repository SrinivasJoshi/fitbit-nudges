import SwiftUI

/// ½ · 1 · 1½ · Custom, for meal portions. fraction is nil while the custom text isn't a number above 0.
struct FoodPortionPicker: View {
    @Binding var fraction: Double?
    @State private var preset: Double      // 0 = custom
    @State private var custom: String

    init(fraction: Binding<Double?>) {
        _fraction = fraction
        let f = fraction.wrappedValue ?? 1
        _preset = State(initialValue: [0.5, 1, 1.5].contains(f) ? f : 0)
        _custom = State(initialValue: Food.editable(f))
    }

    var body: some View {
        Picker("Portion", selection: $preset) {
            Text("½").tag(0.5); Text("1").tag(1.0); Text("1½").tag(1.5); Text("Custom").tag(0.0)
        }
        .pickerStyle(.segmented).controlSize(.large).bareRow()
        .onChange(of: preset) { update() }
        if preset == 0 {
            TextField("Portion, e.g. 0.75", text: $custom).keyboardType(.decimalPad)
                .listRowBackground(Tone.surface)
                .onChange(of: custom) { update() }
        }
    }

    private func update() { fraction = (preset == 0 ? Food.decimal(custom) : preset).flatMap { $0 > 0 ? $0 : nil } }
}
