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
    var subtitle: String {
        switch self {
        case .speak: "Say what you ate"
        case .savedMeal: "Log a meal or ingredients"
        case .newIngredient: "Type in the values"
        case .scanLabel: "Photo of a nutrition label"
        }
    }
    var symbol: String {
        switch self {
        case .speak: "mic"
        case .savedMeal: "fork.knife"
        case .newIngredient: "square.and.pencil"
        case .scanLabel: "camera.viewfinder"
        }
    }
}

/// The + button: a native menu of the ways to add food.
struct FoodAddMenu: View {
    let pick: (FoodAddAction) -> Void
    var body: some View {
        Menu {
            ForEach(FoodAddAction.allCases) { action in
                Button { pick(action) } label: {
                    Label { Text(action.title); Text(action.subtitle) } icon: { Image(systemName: action.symbol) }
                }
            }
        } label: {
            Label("Add food", systemImage: "plus")
        }
        .menuOrder(.fixed)
    }
}

/// Stand-in until the action's own page exists.
struct FoodAddPlaceholder: View {
    @Environment(\.dismiss) private var dismiss
    let action: FoodAddAction
    var body: some View {
        NavigationStack {
            ContentUnavailableView(action.title, systemImage: action.symbol, description: Text("Not built yet."))
                .screenBackground()
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .presentationDetents([.medium])
    }
}
