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
    @State private var addingTo: FoodCategory?   // tapped an empty meal
    @State private var hold = FoodVoiceHold()
    @State private var handoff: FoodVoiceHandoff?
    private let session: FoodSession

    init(session: FoodSession) { _state = State(initialValue: DayState()); self.session = session }

    var body: some View {
        NavigationStack {
            List {
                Section { header }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: Space.m, leading: Space.xxl, bottom: 0, trailing: Space.m))
                if state.cached {
                    Section {
                        Label("Showing what was last loaded", systemImage: "wifi.slash").font(.subheadline).foregroundStyle(Tone.ink2)
                    }
                    .listRowBackground(Tone.surface)
                } else if state.day != nil {
                    ErrorSection(state.error)
                }
                if let day = state.day {
                    // While another day loads, the old one stays in place, dimmed and locked (no spinner flash).
                    Section { SummaryCard(day: day) }.listRowBackground(Tone.surface).opacity(state.stale ? 0.4 : 1).disabled(state.stale)
                    if day.isEmpty {
                        ContentUnavailableView {
                            Label(state.isToday ? "Nothing logged today" : "Nothing logged", systemImage: "fork.knife")
                        }
                        .listRowBackground(Color.clear)
                    } else {
                        ForEach(FoodCategory.allCases) { category in
                            categorySection(category, entries: day.entries(category)).opacity(state.stale ? 0.4 : 1).disabled(state.stale)
                        }
                    }
                } else if let error = state.error {
                    LoadFailedRow(title: "Couldn’t load this day", error: error, busy: state.loading) { reload() }
                } else {
                    LoadingRow()
                }
            }
            .surfaceRows()
            .contentMargins(.top, Space.m, for: .scrollContent)
            .listSectionSpacing(Space.xxl)
            .refreshable { await state.load() }
            .task(id: state.date) { await state.load() }
            .toolbar(.hidden, for: .navigationBar)   // the header row holds the date and the gear
            .floatingButtons { FoodAddBar(hold: hold, savedMeal: { adding = .savedMeal }) { handoff = $0; adding = .speak } }
            .overlay(alignment: .bottom) { if let since = hold.since { FoodHoldOverlay(hold: hold, since: since) } }
            .sheet(isPresented: $showingSettings, onDismiss: reload) { FoodSettingsScreen(session: session) }
            .sheet(item: $adding, onDismiss: { handoff = nil }) { action in
                switch action {
                case .savedMeal: FoodAddEntry(state: state)
                case .newIngredient: FoodIngredientForm(original: nil)
                case .labelCamera: FoodLabelScan(source: .camera)
                case .labelPhotos: FoodLabelScan(source: .photos)
                case .speak: FoodVoiceScreen(state: state, handoff: handoff)
                }
            }
            // Adding, editing and voice save optimistically through state.apply, which reloads by itself.
            .sheet(item: $addingTo) { FoodAddEntry(state: state, category: $0) }
            .sheet(item: $editing) { FoodEditEntry(entry: $0, state: state) }
            .onChange(of: state.day, initial: true) { openForTesting() }   // initial: day may already be there from the cache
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
        case "scan-label": adding = .labelCamera
        case "voice": adding = .speak
        #if AIR_DIAGNOSTICS
        case "voice-hold": hold.preview()
        #endif
        case "edit-entry": editing = all.first { $0.kind == "meal" } ?? all.first
        case "edit-entry-items": editing = all.first { $0.kind != "meal" }
        default: break
        }
    }

    /// "Today" and the date (tap: pick a day) on the left; ‹ › and the gear on the right.
    private var header: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: Space.s) {
                Button { picking = true } label: {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(Food.title(state.date)).font(.screenTitle).foregroundStyle(Tone.ink)
                        HStack(spacing: Space.xs) {
                            Text(Food.subtitle(state.date)).font(.subheadline)
                            Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(Tone.ink3)
                        }
                        .foregroundStyle(Tone.ink2)
                    }
                    .frame(minHeight: Size.hit)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Choose date, \(Food.subtitle(state.date))")
                if !state.isToday {
                    PillButton(title: "Back to today", symbol: "arrow.uturn.backward") { state.show(Food.today()) }
                }
            }
            Spacer(minLength: Space.m)
            Button { state.show(Food.shift(state.date, by: -1)) } label: { icon("chevron.left") }
                .foregroundStyle(Tone.moss)
                .accessibilityLabel("Previous day")
            Button { state.show(Food.shift(state.date, by: 1)) } label: { icon("chevron.right") }
                .foregroundStyle(state.isToday ? Tone.ink3 : Tone.moss)
                .disabled(state.isToday)
                .accessibilityLabel("Next day")
            Button { showingSettings = true } label: { icon("gearshape") }
                .foregroundStyle(Tone.ink2)
                .accessibilityLabel("Settings")
        }
        .buttonStyle(.borderless)
    }

    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.title3.weight(.semibold)).frame(width: Size.hit, height: Size.hit).contentShape(Rectangle())
    }

    /// An empty meal is just its header with Add; a filled one lists its entries and their kcal.
    private func categorySection(_ category: FoodCategory, entries: [LogEntry]) -> some View {
        Section {
            ForEach(entries) { entry in
                Button { editing = entry } label: {
                    FoodMacroRow(note: entry.portionLabel, protein: entry.protein, carbs: entry.carbs, fat: entry.fat, kcal: entry.kcal) {
                        Text(entry.displayName)
                    }
                }
                    .disabled(entry.isPending)   // not saved yet: nothing to open
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        if !entry.isPending {
                            Button("Delete", systemImage: "trash", role: .destructive) { state.delete(entry) }
                        }
                    }
            }
            .listRowBackground(Tone.surface)
        } header: {
            header(category, entries: entries)
        }
        .listSectionSpacing(entries.isEmpty ? Space.xs : Space.xxl)   // empty meals are just headers, so they sit closer
    }

    private func header(_ category: FoodCategory, entries: [LogEntry]) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(category.title).font(.title3.weight(.semibold)).foregroundStyle(Tone.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if entries.isEmpty {
                Button { addingTo = category } label: {
                    Label("Add", systemImage: "plus").font(.subheadline.weight(.semibold)).foregroundStyle(Tone.moss)
                        .frame(minHeight: Size.hit).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Add to \(category.title)")
            } else {
                Text("\(Food.number(entries.reduce(0) { $0 + $1.kcal })) kcal")
                    .font(.subheadline).monospacedDigit().foregroundStyle(Tone.ink2)
            }
        }
    }
}

/// Holding +: the clock and what letting go will do. The finger stays on +; this only shows.
private struct FoodHoldOverlay: View {
    let hold: FoodVoiceHold
    let since: Date
    var body: some View {
        VStack(spacing: Space.l) {
            Text(hold.locking ? "Let go to lock. Keep talking after." : hold.cancelling ? "Let go to cancel." : "Listening while you hold. Let go to send, slide up to lock.")
                .font(.subheadline).foregroundStyle(Tone.ink).multilineTextAlignment(.center)
            HStack(spacing: Space.l) {
                Circle().fill(Tone.signal).frame(width: Space.m, height: Space.m)
                TimelineView(.periodic(from: since, by: 1)) { context in
                    Text(Format.duration(context.date.timeIntervalSince(since))).monospacedDigit().foregroundStyle(Tone.signal)
                }
                Label("Slide to cancel", systemImage: "chevron.left").font(.subheadline).foregroundStyle(Tone.ink2)
                Spacer()
                Image(systemName: hold.locking ? "lock.fill" : hold.cancelling ? "xmark" : "mic.fill")
                    .font(.title3).foregroundStyle(Tone.onMoss)
                    .frame(width: Size.fab, height: Size.fab).background(hold.cancelling ? Tone.signal : Tone.moss, in: Circle())
            }
            .padding(.leading, Space.xxl).padding(.trailing, Space.m).padding(.vertical, Space.m)
            .background(Tone.surface, in: Capsule())
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .background(Tone.canvas.opacity(0.95).ignoresSafeArea())
        .allowsHitTesting(false)
    }
}

/// Calories against the target, then protein, carbs and fat.
private struct SummaryCard: View {
    let day: DayLog
    var body: some View {
        let kcal = day.totals.kcal ?? 0, target = day.target
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("Calories").font(.footnote).foregroundStyle(Tone.ink2)
                    HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                        Text(Food.number(kcal)).scaledFont(TextSize.hero, .light)
                            .foregroundStyle(Tone.ink).minimumScaleFactor(0.6).lineLimit(1)
                        Text(target.map { "/ \(Food.number($0.kcal)) kcal" } ?? "kcal").foregroundStyle(Tone.ink2)
                    }
                }
                Spacer()
                if let target {
                    let over = kcal > target.kcal
                    StatStack(value: Food.number(abs(target.kcal - kcal)), caption: over ? "over" : "left", alignment: .trailing,
                              valueFont: .title2, valueColor: over ? Tone.signal : Tone.ink, captionFont: .footnote)
                }
            }
            if let target, target.kcal > 0 {
                MilestoneTrack(progress: kcal / target.kcal).padding(.top, Space.l)
            }
            HStack(alignment: .top, spacing: Space.xl) {
                Macro(title: "Protein", value: day.totals.protein ?? 0, target: target?.protein)
                Macro(title: "Carbs", value: day.totals.carbs ?? 0, target: target?.carbs)
                Macro(title: "Fat", value: day.totals.fat ?? 0, target: target?.fat)
            }
            .padding(.top, Space.xl)
        }
        .padding(.vertical, Space.s)
        .accessibilityElement(children: .combine)
    }
}

private struct Macro: View {
    let title: String, value: Double, target: Double?
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(title).font(.footnote).foregroundStyle(Tone.ink2)
            (Text(Food.grams(value)).foregroundStyle(Tone.ink)
             + Text(target.map { " / \(Food.number($0)) g" } ?? " g").font(.footnote).foregroundStyle(Tone.ink2))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            if let target, target > 0 {
                MilestoneTrack(progress: value / target, height: 5, overColor: Tone.signal)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
                .padding(.horizontal, Space.xl)
                .frame(maxHeight: .infinity, alignment: .top)
                .sheetChrome("Choose day", cancel: { dismiss() }, save: SheetSave(title: "Show") { pick(Food.day(date)); dismiss() })
        }
        .presentationDetents([.medium, .large])
    }
}
