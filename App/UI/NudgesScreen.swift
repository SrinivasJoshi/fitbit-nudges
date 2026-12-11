import SwiftUI

/// Custom Nudges: unlimited reminders beyond the band's 8 alarm slots. Each is a
/// soft phone-driven Nudge or a reliable native Alarm, with its own days.
struct NudgesScreen: View {
    @EnvironmentObject private var library: AppStore
    @EnvironmentObject private var center: CustomAlarmCenter
    @EnvironmentObject private var band: BandConnection
    @EnvironmentObject private var alerts: AlertCenter
    @EnvironmentObject private var keepAlive: KeepAlive
    @State private var editing: CustomAlarm?
    @State private var adding = false
    @State private var showingSettings = false

    private var items: [CustomAlarm] {
        library.data.customAlarms.sorted { ($0.hour, $0.minute) < ($1.hour, $1.minute) }
    }

    private var activeNudges: Bool { items.contains { $0.enabled && $0.kind == .nudge && $0.days != 0 } }
    private var activeAlarmCount: Int { items.filter { $0.enabled && $0.kind == .alarm && $0.days != 0 }.count }
    private var bandCapacity: Int { band.alarms?.maximum ?? 8 }

    var body: some View {
        NavigationStack {
            List {
                ErrorSection(library.preview ? nil : library.error)
                if !band.keysReady && !library.preview {
                    Section {
                        Label("Import your device key in Settings", systemImage: "key")
                            .foregroundStyle(Tone.signal)
                    }
                    .listRowBackground(Tone.surface)
                }
                if activeNudges && !library.data.alerts.keepAlive && !library.preview {
                    Section {
                        Toggle("Run in background", isOn: Binding(get: { library.data.alerts.keepAlive }, set: setKeepAlive))
                    }
                    .listRowBackground(Tone.surface)
                }
                if items.isEmpty {
                    ContentUnavailableView {
                        Label("No nudges", systemImage: "bell")
                    } description: {
                        Text("Tap + to add one.")
                    }
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(items) { item in
                            NudgeRow(item: item) { editing = item } toggle: { on in
                                update(item) { $0.enabled = on }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button("Delete", systemImage: "trash", role: .destructive) { remove(item) }
                            }
                        }
                    }
                    .listRowBackground(Tone.surface)
                }
                if activeAlarmCount > bandCapacity {
                    Section {
                        Label("Band holds \(bandCapacity) alarms. Extras rotate in.", systemImage: "exclamationmark.triangle")
                            .font(.subheadline).foregroundStyle(Tone.ink2)
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .surfaceRows()
            .navigationTitle("Air Nudges")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { showingSettings = true }
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .floatingButtons { FloatingAddButton(label: "Add nudge") { adding = true } }
            .sheet(isPresented: $adding) { NudgeEditor(original: nil) }
            .sheet(item: $editing) { NudgeEditor(original: $0) }
            .sheet(isPresented: $showingSettings) { SettingsScreen() }
        }
    }

    private func update(_ item: CustomAlarm, _ change: (inout CustomAlarm) -> Void) {
        library.change { data in
            if let i = data.customAlarms.firstIndex(where: { $0.id == item.id }) { change(&data.customAlarms[i]) }
        }
        center.start()
    }
    private func setKeepAlive(_ on: Bool) {
        library.change { $0.alerts.keepAlive = on }
        on ? keepAlive.start() : keepAlive.stop()
        alerts.scheduleNextCheck()
    }
    private func remove(_ item: CustomAlarm) {
        library.change { $0.customAlarms.removeAll { $0.id == item.id } }
        center.start() // reconcile clears the band slot it used to own
    }
}

private struct NudgeRow: View {
    let item: CustomAlarm
    let open: () -> Void
    let toggle: (Bool) -> Void
    var body: some View {
        HStack(spacing: Space.l) {
            VStack(alignment: .leading, spacing: 0) {
                    Text(item.time).scaledFont(TextSize.time, .light)
                        .foregroundStyle(item.enabled ? Tone.ink : Tone.ink3)
                    HStack(spacing: Space.s) {
                        Text(item.kind.title).fontWeight(.medium)
                            .foregroundStyle(item.kind == .alarm ? Tone.signal : Tone.moss)
                        Text(item.label.isEmpty ? item.daysLabel : "\(item.label) · \(item.daysLabel)")
                            .foregroundStyle(Tone.ink2).lineLimit(1)
                    }
                    .font(.subheadline)
            }
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            .onTapGesture(perform: open)
            .accessibilityAddTraits(.isButton)
            Toggle("Enabled", isOn: Binding(get: { item.enabled }, set: toggle)).labelsHidden()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.time), \(item.kind.title), \(item.daysLabel), \(item.enabled ? "on" : "off")")
    }
}

struct NudgeEditor: View {
    @EnvironmentObject private var library: AppStore
    @EnvironmentObject private var center: CustomAlarmCenter
    @Environment(\.dismiss) private var dismiss
    let original: CustomAlarm?
    @State private var time: Date
    @State private var days: UInt8
    @State private var kind: ScheduleKind
    @State private var label: String

    private static let dayLetters = ["M", "T", "W", "T", "F", "S", "S"]

    init(original: CustomAlarm?) {
        self.original = original
        let cal = Calendar.current
        let base = cal.date(bySettingHour: original?.hour ?? 9, minute: original?.minute ?? 0, second: 0, of: Date()) ?? Date()
        _time = State(initialValue: base)
        _days = State(initialValue: original?.days ?? CustomAlarm.everyDay)
        _kind = State(initialValue: original?.kind ?? .nudge)
        _label = State(initialValue: original?.label ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section { DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute).datePickerStyle(.wheel) }
                    .listRowBackground(Tone.surface)
                Section("Repeat") {
                    // Columns touch, so the whole row is tappable; each column is at least 44 pt tall.
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { bit in
                            let on = days & (1 << bit) != 0
                            Button { days ^= (1 << bit) } label: {
                                Text(Self.dayLetters[bit]).font(.subheadline.weight(.semibold))
                                    .frame(width: Size.dayCircle, height: Size.dayCircle)
                                    .background(on ? Tone.moss : Tone.sunken, in: Circle())
                                    .foregroundStyle(on ? Tone.onMoss : Tone.ink2)
                                    .frame(maxWidth: .infinity, minHeight: Size.hit)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(PressStyle())
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    HStack(spacing: Space.m) {
                        preset("Every day", CustomAlarm.everyDay)
                        preset("Weekdays", CustomAlarm.weekdays)
                        preset("Weekends", CustomAlarm.weekends)
                    }
                }
                .listRowBackground(Tone.surface)
                Section("Type") {
                    Picker("Type", selection: $kind) {
                        ForEach(ScheduleKind.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).controlSize(.large)
                    Text(kind == .nudge ? "3 hard buzzes, then stops." : "Buzzes until you double-tap the band.")
                        .font(.subheadline).foregroundStyle(Tone.ink2)
                }
                .listRowBackground(Tone.surface)
                Section { TextField("Label (optional)", text: $label) }.listRowBackground(Tone.surface)
            }
            .sheetChrome(original == nil ? "New nudge" : "Edit nudge", cancel: { dismiss() })
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: Space.m) {
                    if let error = library.error {
                        Text(error).font(.subheadline).foregroundStyle(Tone.signal)
                    }
                    if clash != nil {
                        Text("A \(clash!.kind.title.lowercased()) already exists at this time.")
                            .font(.subheadline).foregroundStyle(Tone.signal)
                    }
                    PillButton(title: "Save", prominent: true, fill: true) { save() }
                        .disabled(days == 0 || clash != nil)
                }
                .padding(.horizontal, Space.xxl).padding(.bottom, Space.m)
                .frame(maxWidth: .infinity)
                .background(Tone.canvas)
            }
        }
    }

    private func preset(_ title: String, _ value: UInt8) -> some View {
        PillButton(title: title, prominent: days == value, fill: true) { days = value }
            .accessibilityAddTraits(days == value ? .isSelected : [])
    }

    /// Another reminder at the same minute on any shared day would fire together.
    private var clash: CustomAlarm? {
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        return library.data.customAlarms.first {
            $0.id != original?.id && $0.hour == c.hour && $0.minute == c.minute && $0.days & days != 0
        }
    }

    private func save() {
        guard clash == nil, days != 0 else { return }
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        // Stay open when the save is refused so the error above is seen.
        let saved = library.change { data in
            if let o = original, let i = data.customAlarms.firstIndex(where: { $0.id == o.id }) {
                data.customAlarms[i].hour = c.hour ?? 0
                data.customAlarms[i].minute = c.minute ?? 0
                data.customAlarms[i].days = days
                data.customAlarms[i].kind = kind
                data.customAlarms[i].label = label
            } else {
                data.customAlarms.append(CustomAlarm(hour: c.hour ?? 0, minute: c.minute ?? 0, days: days, kind: kind, label: label))
            }
        }
        guard saved else { return }
        center.start()
        dismiss()
    }
}
