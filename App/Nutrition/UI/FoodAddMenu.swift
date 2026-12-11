import SwiftUI

/// What the + on Today can start. Each case gets its page as it is built.
enum FoodAddAction: String, Identifiable, CaseIterable {
    case speak, savedMeal, newIngredient, labelCamera, labelPhotos
    var id: String { rawValue }
    var title: String {
        switch self {
        case .speak: "Speak"
        case .savedMeal: "Add saved meal"
        case .newIngredient: "Add new ingredient"
        case .labelCamera: "Take label photo"
        case .labelPhotos: "Upload label photo"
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
        FloatingIcon(symbol: "plus")
            // Same press feedback as PressStyle (Theme.swift); a DragGesture can't use a ButtonStyle.
            .scaleEffect(pressing ? 0.97 : 1).opacity(pressing ? 0.85 : 1).animation(Motion.press, value: pressing)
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
            // A firm tick when the hold starts listening. (.start plays only on watchOS.)
            .sensoryFeedback(.impact(weight: .medium), trigger: hold.since) { _, new in new != nil }
            .confirmationDialog("Add food", isPresented: $showing) {
                ForEach(FoodAddAction.allCases) { action in Button(action.title) { pick(action) } }
            } message: { Text("Or hold + to speak.") }
            .accessibilityLabel("Add food")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { showing = true }
    }
}

/// The round moss button that floats bottom right, above the tab bar. The canvas ring separates it from rows scrolling under it.
struct FloatingIcon: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol).font(.title2.weight(.semibold)).foregroundStyle(Tone.onMoss)
            .frame(width: Size.fab, height: Size.fab).background(Tone.moss, in: Circle())
            .padding(3).background(Tone.canvas, in: Circle()).contentShape(Circle())
    }
}

/// The round + as a plain button: Nudges, Ingredients and Meals. (Today's + also holds to talk: FoodAddMenu.)
struct FloatingAddButton: View {
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) { FloatingIcon(symbol: "plus") }
            .buttonStyle(PressStyle())
            .accessibilityLabel(label)
    }
}

/// Small centred help text under a section.
struct FoodHint: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.footnote).foregroundStyle(Tone.ink3).multilineTextAlignment(.center).frame(maxWidth: .infinity)
    }
}

extension View {
    /// A list row with no card behind it and no side insets: segmented pickers sit bare on the canvas.
    func bareRow() -> some View {
        listRowBackground(Color.clear).listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: Space.xs, leading: 0, bottom: Space.m, trailing: 0))
    }
    /// Buttons pinned to the bottom of a tab, above the tab bar; content scrolls clear of them.
    func floatingButtons<Content: View>(alignment: HorizontalAlignment = .trailing, @ViewBuilder _ content: () -> Content) -> some View {
        safeAreaInset(edge: .bottom, alignment: alignment) {
            HStack(spacing: Space.l) { content() }.padding(.horizontal, Space.xxl).padding(.bottom, Space.xxl)
        }
    }
}
