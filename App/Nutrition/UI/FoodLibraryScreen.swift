import SwiftUI

/// Library tab: ingredients or meals. Each list owns its search (FoodSearchField) and + button.
struct FoodLibraryScreen: View {
    enum Section: String, CaseIterable { case ingredients = "Ingredients", meals = "Meals" }
    @State private var section: Section = FoodAPI.debugOpen?.hasPrefix("meal") == true ? .meals : .ingredients
    private let session = FoodSession.shared

    var body: some View {
        if session.signedIn { library } else { FoodLoginScreen(session: session) }
    }

    private var library: some View {
        NavigationStack {
            Group {
                switch section {
                case .ingredients: FoodIngredientsList()
                case .meals: FoodMealsList()
                }
            }
            .contentMargins(.top, Space.l, for: .scrollContent)   // room between the segmented control and search
            .navigationTitle("Library")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Show", selection: $section) {
                        ForEach(Section.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    .pickerStyle(.segmented).frame(width: 240)
                }
            }
        }
    }
}
