import AVFoundation
import SwiftUI

/// POST /voice/meal: what was said, as ingredient rows. grams nil = no weight said; unmatched = foods not in the library.
struct MealVoiceResult: Decodable, Equatable, Identifiable {
    struct Item: Decodable, Equatable { let ingredient: Ingredient; let grams: Double?; let spoken: String }
    struct Unmatched: Decodable, Equatable { let spoken: String; let grams: Double? }
    let transcript: String
    let name: String?
    let items: [Item]
    let unmatched: [Unmatched]
    var id: String { transcript }

    var lines: [FoodIngredientLine] {
        items.map { FoodIngredientLine(ingredient: $0.ingredient, grams: $0.grams.map(Food.editable) ?? "") }
    }
    /// Shown above the builder's ingredients so nothing said is silently dropped.
    var notice: String? {
        var parts: [String] = []
        if !unmatched.isEmpty { parts.append("Not in your library: \(unmatched.map(\.spoken).joined(separator: ", ")). Add them below or create them first.") }
        let missing = items.filter { $0.grams == nil }.map(\.ingredient.name)
        if !missing.isEmpty { parts.append("No weight heard for \(missing.joined(separator: ", ")).") }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}

/// Speak a meal's ingredients ("oats 50 grams, banana 70 grams, whey 36 grams") → hands the result to done, which opens the builder.
struct FoodMealVoiceScreen: View {
    let done: (MealVoiceResult) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @State private var phase = Phase.recording
    @State private var recorder: AVAudioRecorder?
    @State private var elapsed: TimeInterval = 0
    @State private var typed = ""
    @State private var levels = [CGFloat](repeating: 0, count: 32)

    private enum Phase { case recording, typing, working, failed(String) }

    var body: some View {
        NavigationStack {
            List { Group { content }.listRowBackground(Tone.surface) }
                .sheetChrome("Speak a meal", cancel: { dismiss() })
                .safeAreaInset(edge: .bottom) { bottomButtons }
                .task { await record() }
                .onDisappear { stop() }
                .onChange(of: scene) { _, now in if now == .background, case .recording = phase { stop(); dismiss() } }
        }
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .recording:
            Section {
                VStack(spacing: Space.xxl) {
                    Image(systemName: "mic.fill").font(.system(size: Size.micTile * 0.4, weight: .semibold)).foregroundStyle(Tone.onMoss)
                        .frame(width: Size.micTile, height: Size.micTile).background(Tone.moss, in: Circle())
                    Waveform(levels: levels)
                    Text(Format.duration(elapsed)).font(.title2).monospacedDigit().foregroundStyle(Tone.ink2)
                }
                .frame(maxWidth: .infinity).padding(.vertical, Space.xxxl)
            } footer: { FoodHint("Say each ingredient with its weight, e.g. “oats 50 grams, banana 70 grams”.") }
        case .typing:
            Section {
                TextField("oats 50 grams, banana 70 grams, whey 36 grams", text: $typed, axis: .vertical).lineLimit(3...8)
            } header: { Text("What goes in the meal?") }
        case .working:
            Section {
                HStack(spacing: Space.l) { ProgressView(); Text("Picking your ingredients…").foregroundStyle(Tone.ink) }
            } footer: { FoodHint("Usually a few seconds.") }
        case .failed(let message):
            ContentUnavailableView {
                Label("Couldn’t read that", systemImage: "exclamationmark.triangle")
            } description: { Text(message) }
                .listRowBackground(Color.clear)
        }
    }

    /// In the bottom half, within thumb reach.
    @ViewBuilder private var bottomButtons: some View {
        VStack(spacing: Space.m) {
            switch phase {
            case .recording:
                PillButton(title: "Stop and send", symbol: "arrow.up", prominent: true, fill: true) { Task { await send() } }.disabled(recorder == nil)
                PillButton(title: "Type instead", symbol: "keyboard", fill: true) { stop(); phase = .typing }
            case .typing:
                PillButton(title: "Send", symbol: "arrow.up", prominent: true, fill: true) { let text = typed; Task { await parse { try await FoodAPI.parseMeal(transcript: text) } } }
                    .disabled(typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                PillButton(title: "Speak instead", symbol: "mic", fill: true) { Task { await record() } }
            case .failed:
                PillButton(title: "Speak again", symbol: "mic", prominent: true, fill: true) { Task { await record() } }
                PillButton(title: "Type instead", symbol: "keyboard", fill: true) { phase = .typing }
            case .working:
                EmptyView()
            }
        }
        .padding(.horizontal, Space.xxl).padding(.bottom, Space.l)
    }

    private func record() async {
        phase = .recording; elapsed = 0; levels = levels.map { _ in 0 }
        guard await AVAudioApplication.requestRecordPermission() else {
            phase = .failed("Microphone access is off. Turn it on in Settings, or type instead."); return
        }
        guard let r = try? await Task.detached(operation: { try FoodVoiceScreen.startRecorder() }).value else {
            phase = .failed("Couldn’t start the microphone. Type instead."); return
        }
        recorder = r
        // Meters only; you end it with Stop and send (a pause mid-list shouldn't cut you off), or at the limit.
        while let r = recorder, r.isRecording, !Task.isCancelled {
            elapsed = r.currentTime
            r.updateMeters()
            levels = Array(levels.dropFirst()) + [CGFloat(min(max((r.averagePower(forChannel: 0) + 50) / 40, 0), 1))]
            if elapsed >= VoiceTuning.limit { await send(); return }
            try? await Task.sleep(for: VoiceTuning.tick)
        }
    }

    private func stop() { FoodVoiceScreen.stop(recorder); recorder = nil }

    private func send() async {
        guard let url = recorder?.url else { return }
        stop()
        guard let wav = try? Data(contentsOf: url) else { phase = .failed("The recording was lost. Try again."); return }
        await parse { try await FoodAPI.parseMeal(wav: wav) }
    }

    private func parse(_ call: () async throws -> MealVoiceResult) async {
        phase = .working
        do { done(try await call()); dismiss() }
        catch { if let message = APIError.message(for: error) { phase = .failed(message) } }
    }
}
