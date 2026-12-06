import SwiftUI

/// What the + on Today can start. Each case gets its page as it is built.
enum FoodAddAction: String, Identifiable, CaseIterable {
    case speak, savedMeal, newIngredient, scanLabel
    var id: String { rawValue }
    var title: String {
        switch self {
        case .speak: "Speak"
        case .savedMeal: "Add saved meal"
        case .newIngredient: "Add new ingredient"
        case .scanLabel: "Scan new label"
        }
    }
}

/// The + button. Tap: the ways to add food. Hold: talk (FoodVoiceHold; Today draws the overlay).
struct FoodAddMenu: View {
    let hold: FoodVoiceHold
    let pick: (FoodAddAction) -> Void
    let voice: (FoodVoiceHandoff?) -> Void
    @State private var showing = false
    @GestureState private var pressing = false   // resets when iOS cancels the gesture without onEnded

    var body: some View {
        // A toolbar Menu can't host the hold gesture, so the menu is a dialog opened on tap.
        Image(systemName: "plus").font(.title3.weight(.semibold)).foregroundStyle(Tone.moss)
            .frame(width: 44, height: 44).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($pressing) { _, state, _ in state = true }
                .onChanged { hold.press(); hold.drag = $0.translation }
                .onEnded { _ in
                    switch hold.release() {
                    case .tap: showing = true
                    case .cancel: break
                    case .voice(let handoff): voice(handoff)
                    }
                })
            // Interrupted (a call, Control Center): onEnded never runs, so stop the mic. Next tick, after a normal onEnded.
            .onChange(of: pressing) { _, now in if !now { Task { if hold.pressed { _ = hold.release(cancel: true) } } } }
            .sensoryFeedback(.start, trigger: hold.since) { _, new in new != nil }
            .confirmationDialog("Add food", isPresented: $showing) {
                ForEach(FoodAddAction.allCases) { action in Button(action.title) { pick(action) } }
            } message: { Text("Or hold + to speak.") }
            .accessibilityLabel("Add food")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { showing = true }
    }
}
