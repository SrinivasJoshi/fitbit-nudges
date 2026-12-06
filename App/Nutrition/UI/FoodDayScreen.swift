import SwiftUI

/// Today tab: the day's calories and macros against the target, then entries by
/// meal. Shows login first when this iPhone has no session.
struct FoodDayScreen: View {
    private let session = FoodSession.shared
    var body: some View {
        if session.signedIn { FoodDayView(session: session) } else { FoodLoginScreen(session: session) }
    }
}

private struct FoodDayView: View {
    @State private var state: DayState
    @State private var picking = false
    @State private var showingSettings = false
    @State private var adding: FoodAddAction?
    @State private var editing: LogEntry?
    private let session: FoodSession

    init(session: FoodSession) { _state = State(initialValue: DayState()); self.session = session }

    var body: some View {
        NavigationStack {
            List {
                Section { header }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                if let error = state.error, state.day != nil {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Tone.signal)
                    }
                    .listRowBackground(Tone.surface)
                }
                if let day = state.day {
                    Section { SummaryCard(day: day) }.listRowBackground(Tone.surface)
                    if day.isEmpty {
                        ContentUnavailableView {
                            Label(state.isToday ? "Nothing logged today" : "Nothing logged", systemImage: "fork.knife")
                        } description: {
                            Text("Hold + and say it like you would to a friend: “poha for breakfast, one plate”.")
                        }
                        .listRowBackground(Color.clear)
                    } else {
                        ForEach(FoodCategory.allCases) { category in
                            categorySection(category, entries: day.entries(category))
                        }
                    }
                } else if let error = state.error {
                    ContentUnavailableView {
                        Label("Couldn’t load this day", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(error)
                    } actions: {
                        PillButton(title: "Retry", symbol: "arrow.clockwise", busy: state.loading) { Task { await state.load() } }
                    }
                    .listRowBackground(Color.clear)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200).listRowBackground(Color.clear)
                }
            }
            .surfaceRows()
            .contentMargins(.top, 0, for: .scrollContent)
            .listSectionSpacing(20)
            .refreshable { await state.load() }
            .task(id: state.date) { await state.load() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { showingSettings = true }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Spacer()
                    FoodAddMenu { adding = $0 }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showingSettings, onDismiss: reload) { FoodSettingsScreen(session: session) }
            .sheet(item: $adding, onDismiss: reload) { action in
                switch action {
                case .savedMeal: FoodAddEntry(date: state.date)
                case .newIngredient: FoodIngredientForm(original: nil)
                case .scanLabel: FoodLabelScan(source: .camera)
                case .speak: FoodVoiceScreen(date: state.date)
                }
            }
            .sheet(item: $editing, onDismiss: reload) { FoodEditEntry(entry: $0) }
            .onChange(of: state.day) { openForTesting() }
            .sheet(isPresented: $picking) { FoodDayPicker(selected: state.date) { state.show($0) } }
        }
    }

    private func reload() { Task { await state.load() } }

    /// --food-open settings | add-entry | new-ingredient | edit-entry | edit-entry-items (AIR_DIAGNOSTICS only).
    private func openForTesting() {
        guard let open = FoodAPI.debugOpen, let day = state.day, !showingSettings, adding == nil, editing == nil else { return }
        let all = FoodCategory.allCases.flatMap(day.entries)
        switch open {
        case "settings": showingSettings = true
        case "add-entry": adding = .savedMeal
        case "new-ingredient": adding = .newIngredient
        case "scan-label": adding = .scanLabel
        case "voice": adding = .speak
        case "edit-entry": editing = all.first { $0.kind == "meal" } ?? all.first
        case "edit-entry-items": editing = all.first { $0.kind != "meal" }
        default: break
        }
    }

    private var header: some View {
        HStack {
            Button { state.show(Food.shift(state.date, by: -1)) } label: {
                Image(systemName: "chevron.left").font(.title3.weight(.semibold)).frame(width: 44, height: 44)
            }
            .foregroundStyle(Tone.moss)
            .accessibilityLabel("Previous day")
            Spacer()
            VStack(spacing: 2) {
                Button { picking = true } label: {
                    VStack(spacing: 2) {
                        Text(Food.title(state.date)).font(.system(size: 28, weight: .bold)).foregroundStyle(Tone.ink)
                        Label(Food.subtitle(state.date), systemImage: "calendar")
                            .font(.subheadline).foregroundStyle(Tone.ink2)
                    }
                }
                .accessibilityLabel("Choose date, \(Food.subtitle(state.date))")
                if !state.isToday {
                    Button("Back to today") { state.show(Food.today()) }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Tone.moss)
                }
            }
            Spacer()
            Button { state.show(Food.shift(state.date, by: 1)) } label: {
                Image(systemName: "chevron.right").font(.title3.weight(.semibold)).frame(width: 44, height: 44)
            }
            .foregroundStyle(state.isToday ? Tone.ink3 : Tone.moss)
            .disabled(state.isToday)
            .accessibilityLabel("Next day")
        }
        .buttonStyle(.borderless)
    }

    private func categorySection(_ category: FoodCategory, entries: [LogEntry]) -> some View {
        Section {
            if entries.isEmpty {
                Text("Nothing yet").font(.subheadline).foregroundStyle(Tone.ink2)
                    .listRowBackground(RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(Tone.hairline, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])).padding(1))
            } else {
                ForEach(entries) { entry in
                    Button { editing = entry } label: { EntryRow(entry: entry) }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button("Delete", systemImage: "trash", role: .destructive) { Task { await state.delete(entry) } }
                        }
                }
                .listRowBackground(Tone.surface)
            }
        } header: {
            HStack(alignment: .firstTextBaseline) {
                Text(category.title).font(.title3.weight(.semibold)).foregroundStyle(Tone.ink)
                Spacer()
                Text("\(Food.number(entries.reduce(0) { $0 + $1.kcal })) kcal")
                    .font(.subheadline).monospacedDigit().foregroundStyle(Tone.ink2)
            }
            .textCase(nil)
            .accessibilityAddTraits(.isHeader)
        }
    }
}

/// Calories against the target, then protein, carbs and fat.
private struct SummaryCard: View {
    let day: DayLog
    var body: some View {
        let kcal = day.totals.kcal ?? 0, target = day.target
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Calories").font(.footnote).foregroundStyle(Tone.ink2)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(Food.number(kcal)).font(.system(size: 54, weight: .light)).monospacedDigit()
                            .foregroundStyle(Tone.ink).minimumScaleFactor(0.6).lineLimit(1)
                        Text(target.map { "/ \(Food.number($0.kcal)) kcal" } ?? "kcal").foregroundStyle(Tone.ink2)
                    }
                }
                Spacer()
                if let target {
                    let over = kcal > target.kcal
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(Food.number(abs(target.kcal - kcal))).font(.title2).monospacedDigit()
                            .foregroundStyle(over ? Tone.signal : Tone.ink)
                        Text(over ? "over" : "left").font(.footnote).foregroundStyle(Tone.ink2)
                    }
                }
            }
            if let target, target.kcal > 0 {
                MilestoneTrack(progress: kcal / target.kcal, ticks: []).padding(.top, 14)
            }
            HStack(alignment: .top, spacing: 16) {
                Macro(title: "Protein", value: day.totals.protein ?? 0, target: target?.protein)
                Macro(title: "Carbs", value: day.totals.carbs ?? 0, target: target?.carbs)
                Macro(title: "Fat", value: day.totals.fat ?? 0, target: target?.fat)
            }
            .padding(.top, 18)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

private struct Macro: View {
    let title: String, value: Double, target: Double?
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.footnote).foregroundStyle(Tone.ink2)
            (Text(Food.number(value, decimals: 1)).foregroundStyle(Tone.ink)
             + Text(target.map { " / \(Food.number($0)) g" } ?? " g").font(.footnote).foregroundStyle(Tone.ink2))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            if let target, target > 0 {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Tone.sunken)
                        Capsule().fill(value > target ? Tone.signal : Tone.moss)
                            .frame(width: geo.size.width * min(1, value / target))
                    }
                }
                .frame(height: 5)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct EntryRow: View {
    let entry: LogEntry
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(entry.displayName).lineLimit(1).foregroundStyle(Tone.ink)
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(entry.portionLabel).foregroundStyle(Tone.moss).lineLimit(1)
                    grams("P", entry.protein)
                    grams("C", entry.carbs)
                    grams("F", entry.fat)
                }
                .font(.subheadline)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 0) {
                Text(Food.number(entry.kcal)).monospacedDigit().foregroundStyle(Tone.ink)
                Text("kcal").font(.caption).foregroundStyle(Tone.ink2)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func grams(_ letter: String, _ value: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(letter).font(.caption.weight(.bold)).foregroundStyle(Tone.ink2)
            (Text(Food.number(value)).foregroundStyle(Tone.ink) + Text("g").foregroundStyle(Tone.ink2)).monospacedDigit()
        }
        .lineLimit(1)
    }
}

private struct FoodDayPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    let pick: (String) -> Void

    init(selected: String, pick: @escaping (String) -> Void) {
        _date = State(initialValue: Food.date(selected) ?? Date()); self.pick = pick
    }

    var body: some View {
        NavigationStack {
            DatePicker("Day", selection: $date, in: ...Date(), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .environment(\.timeZone, Food.calendar.timeZone)
                .padding(.horizontal)
                .frame(maxHeight: .infinity, alignment: .top)
                .screenBackground()
                .navigationTitle("Choose day")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Show") { pick(Food.day(date)); dismiss() } }
                }
        }
        .presentationDetents([.medium, .large])
    }
}
