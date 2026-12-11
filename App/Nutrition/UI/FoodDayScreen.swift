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
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                if state.cached {
                    Section {
                        Label("Showing what was last loaded", systemImage: "wifi.slash").font(.subheadline).foregroundStyle(Tone.ink2)
                    }
                    .listRowBackground(Tone.surface)
                } else if state.day != nil {
                    ErrorSection(state.error)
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
                    LoadFailedRow(title: "Couldn’t load this day", error: error, busy: state.loading) { reload() }
                } else {
                    LoadingRow()
                }
            }
            .surfaceRows()
            .contentMargins(.top, 0, for: .scrollContent)
            .listSectionSpacing(Space.xxl)
            .refreshable { await state.load() }
            .task(id: state.date) { await state.load() }
            .toolbar {
                if !state.isToday {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Today", systemImage: "arrow.uturn.backward") { state.show(Food.today()) }
                            .labelStyle(.titleAndIcon)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { showingSettings = true }
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .floatingButtons { FoodAddMenu(hold: hold, pick: { adding = $0 }) { handoff = $0; adding = .speak } }
            .overlay(alignment: .bottom) { if let since = hold.since { FoodHoldOverlay(hold: hold, since: since) } }
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showingSettings, onDismiss: reload) { FoodSettingsScreen(session: session) }
            .sheet(item: $adding, onDismiss: { handoff = nil; reload() }) { action in
                switch action {
                case .savedMeal: FoodAddEntry(date: state.date)
                case .newIngredient: FoodIngredientForm(original: nil)
                case .labelCamera: FoodLabelScan(source: .camera)
                case .labelPhotos: FoodLabelScan(source: .photos)
                case .speak: FoodVoiceScreen(date: state.date, handoff: handoff)
                }
            }
            .sheet(item: $addingTo, onDismiss: reload) { FoodAddEntry(date: state.date, category: $0) }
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

    private var header: some View {
        HStack {
            Button { state.show(Food.shift(state.date, by: -1)) } label: {
                Image(systemName: "chevron.left").font(.title3.weight(.semibold)).frame(width: Size.hit, height: Size.hit)
            }
            .foregroundStyle(Tone.moss)
            .accessibilityLabel("Previous day")
            Spacer()
            Button { picking = true } label: {
                VStack(spacing: Space.xxs) {
                    Text(Food.title(state.date)).font(.screenTitle).foregroundStyle(Tone.ink)
                    Label(Food.subtitle(state.date), systemImage: "calendar")
                        .font(.subheadline).foregroundStyle(Tone.ink2)
                }
                .frame(minHeight: Size.hit)
            }
            .accessibilityLabel("Choose date, \(Food.subtitle(state.date))")
            Spacer()
            Button { state.show(Food.shift(state.date, by: 1)) } label: {
                Image(systemName: "chevron.right").font(.title3.weight(.semibold)).frame(width: Size.hit, height: Size.hit)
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
                Button { addingTo = category } label: {
                    Label {
                        Text("Add to \(category.title)").foregroundStyle(Tone.ink2)
                    } icon: {
                        Image(systemName: "plus.circle.fill").foregroundStyle(Tone.moss)
                    }
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, minHeight: Size.hit, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .listRowBackground(RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                        .strokeBorder(Tone.hairline, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])).padding(1))
            } else {
                ForEach(entries) { entry in
                    Button { editing = entry } label: {
                        FoodMacroRow(note: entry.portionLabel, protein: entry.protein, carbs: entry.carbs, fat: entry.fat, kcal: entry.kcal) {
                            Text(entry.displayName)
                        }
                    }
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
            .accessibilityAddTraits(.isHeader)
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
        .background(Tone.canvas.opacity(0.85).ignoresSafeArea())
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
            (Text(Food.number(value, decimals: 1)).foregroundStyle(Tone.ink)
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
