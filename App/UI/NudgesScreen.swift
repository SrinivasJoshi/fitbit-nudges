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
                if let error = library.error, !library.preview {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Tone.signal)
                    }
                    .listRowBackground(Tone.surface)
                }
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
            .floatingButtons { Button { adding = true } label: { FloatingIcon(symbol: "plus") }.accessibilityLabel("Add nudge") }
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
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                    Text(item.time).font(.system(size: 38, weight: .light)).monospacedDigit()
                        .foregroundStyle(item.enabled ? Tone.ink : Tone.ink3)
                    HStack(spacing: 6) {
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
        .padding(.vertical, 0)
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
                    HStack(spacing: 8) {
                        ForEach(0..<7, id: \.self) { bit in
                            let on = days & (1 << bit) != 0
                            Button { days ^= (1 << bit) } label: {
                                Text(Self.dayLetters[bit]).font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 40)
                                    .background(on ? Tone.moss : Tone.sunken, in: Circle())
                                    .foregroundStyle(on ? Tone.onMoss : Tone.ink2)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.borderless)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    HStack {
                        preset("Every day", CustomAlarm.everyDay)
                        Spacer()
                        preset("Weekdays", CustomAlarm.weekdays)
                        Spacer()
                        preset("Weekends", CustomAlarm.weekends)
                    }
                }
                .listRowBackground(Tone.surface)
                Section("Type") {
                    Picker("Type", selection: $kind) {
                        ForEach(ScheduleKind.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented)
                    Text(kind == .nudge ? "3 hard buzzes, then stops." : "Buzzes until you double-tap the band.")
                        .font(.subheadline).foregroundStyle(Tone.ink2)
                }
                .listRowBackground(Tone.surface)
                Section { TextField("Label (optional)", text: $label) }.listRowBackground(Tone.surface)
            }
            .surfaceRows()
            .navigationTitle(original == nil ? "New nudge" : "Edit nudge")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    if let error = library.error {
                        Text(error).font(.subheadline).foregroundStyle(Tone.signal)
                    }
                    if clash != nil {
                        Text("A \(clash!.kind.title.lowercased()) already exists at this time.")
                            .font(.subheadline).foregroundStyle(Tone.signal)
                    }
                    Button { save() } label: {
                        Text("Save").font(.body.weight(.semibold)).frame(width: 160, height: 22)
                    }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                    .disabled(days == 0 || clash != nil)
                }
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
                .background(Tone.canvas)
            }
        }
    }

    private func preset(_ title: String, _ value: UInt8) -> some View {
        Button(title) { days = value }
            .buttonStyle(.borderless)
            .font(.subheadline.weight(days == value ? .semibold : .regular))
            .foregroundStyle(days == value ? Tone.moss : Tone.ink2)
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
