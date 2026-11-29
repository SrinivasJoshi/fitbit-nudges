import SwiftUI
import UniformTypeIdentifiers

/// The one settings sheet: import the device key, send a test buzz, and toggle
/// the background runtime. Everything needed to set up and verify the app.
struct SettingsScreen: View {
    @EnvironmentObject private var library: AppStore
    @EnvironmentObject private var band: BandConnection
    @EnvironmentObject private var alerts: AlertCenter
    @EnvironmentObject private var keepAlive: KeepAlive
    @EnvironmentObject private var center: CustomAlarmCenter
    @Environment(\.dismiss) private var dismiss
    @State private var importing = false
    @State private var message: String?
    @State private var confirmReplace = false

    var body: some View {
        NavigationStack {
            Form {
                if let error = library.error, !library.preview {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Tone.signal)
                    }
                    .listRowBackground(Tone.surface)
                }
                Section {
                    LabeledContent("Status", value: band.keysReady ? "Stored on this iPhone" : "Not imported")
                    Button(band.keysReady ? "Replace key file" : "Import key file") {
                        if band.keysReady { confirmReplace = true } else { importing = true }
                    }
                    .disabled(library.preview || band.active)
                    .confirmationDialog("Replace the stored key?", isPresented: $confirmReplace, titleVisibility: .visible) {
                        Button("Choose new key file", role: .destructive) { importing = true }
                    } message: { Text("Only needed if your band was reset.") }
                    if let message { Text(message).font(.subheadline).foregroundStyle(Tone.ink2) }
                } header: { Text("Device key") }
                .listRowBackground(Tone.surface)

                if !library.preview {
                    Section {
                        Button("Test nudge now", systemImage: "waveform") { center.testNudge() }
                            .disabled(alerts.delivering)
                        Button("Test nudge in 1 minute", systemImage: "timer") { center.testNudge(after: 60) }
                        if let pending = center.pendingTest {
                            Text("Due \(pending.formatted(date: .omitted, time: .standard))")
                                .font(.subheadline).foregroundStyle(Tone.ink2)
                        }
                    } header: { Text("Test") } footer: {
                        if let m = center.lastMessage { Text("Last: \(m)") }
                    }
                    .listRowBackground(Tone.surface)

                    Section {
                        Toggle(isOn: Binding(get: { library.data.alerts.keepAlive }, set: setKeepAlive)) {
                            Text("Run in background")
                        }
                    } footer: { Text("Needed for nudges when locked.") }
                    .listRowBackground(Tone.surface)
                }
            }
            .surfaceRows()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                do {
                    let url = try result.get()
                    let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let data = try Data(contentsOf: url)
                    guard data.count <= 16384 else { throw DeviceKeys.Failure.invalid }
                    try DeviceKeys.store(data); band.refreshKeys()
                    message = "Keys stored. Delete the imported file."
                } catch { message = "Not a valid key file." }
            }
        }
    }

    private func setKeepAlive(_ on: Bool) {
        library.change { $0.alerts.keepAlive = on }
        on ? keepAlive.start() : keepAlive.stop()
        alerts.scheduleNextCheck()
    }
}
