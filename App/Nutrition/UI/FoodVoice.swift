import AVFoundation
import SwiftUI

/// Speak what you ate → parse → (answer questions) → confirm. Nothing is logged until Confirm.
struct FoodVoiceScreen: View {
    let date: String
    @Environment(\.dismiss) private var dismiss
    @State private var phase = Phase.recording
    @State private var recorder: AVAudioRecorder?
    @State private var elapsed: TimeInterval = 0
    @State private var typed = ""
    @State private var answer = ""
    @State private var busy = false
    @State private var error: String?
    @State private var retry: (() async -> Void)?   // the last parse, for "Retry" (the recording is kept)
    @State private var addingIngredient = false

    private enum Phase { case recording, typing, working(String?), draft(VoiceDraft), failed(String) }
    private static let limit: TimeInterval = 30

    var body: some View {
        NavigationStack {
            List {
                Group { content }.listRowBackground(Tone.surface)
            }
            .surfaceRows()
            .navigationTitle(draft == nil ? "Logging by voice" : "Check and log")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(draft == nil ? "Cancel" : "Discard") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) { if let draft { confirmBar(draft) } }
            .sheet(isPresented: $addingIngredient) {
                FoodIngredientForm(original: nil) { added in
                    if let draft { Task { await reply(draft, "I added \(added.name).") } }
                }
            }
            .task { await start() }
            .onDisappear { stopRecording() }
        }
    }

    private var draft: VoiceDraft? { if case .draft(let d) = phase { d } else { nil } }

    @ViewBuilder private var content: some View {
        switch phase {
        case .recording:
            Section {
                VStack(spacing: 14) {
                    Image(systemName: "mic.fill").font(.system(size: 34)).foregroundStyle(Tone.onMoss)
                        .frame(width: 84, height: 84).background(Tone.moss, in: Circle())
                    Text("\(clock(elapsed)) / \(clock(Self.limit))").font(.title2).monospacedDigit().foregroundStyle(Tone.ink)
                    Text("Listening. Say it like you would to a friend: “poha for breakfast, one plate”.")
                        .multilineTextAlignment(.center).foregroundStyle(Tone.ink2)
                    PillButton(title: "Stop and send", symbol: "arrow.up", prominent: true) { Task { await send() } }
                        .disabled(recorder == nil)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 12)
            }
            Section { Button("Type instead") { stopRecording(); phase = .typing } }
        case .typing:
            Section {
                TextField("100 grams of paneer for lunch", text: $typed, axis: .vertical).lineLimit(2...6)
            } header: { Text("What did you eat?").textCase(nil) }
            Section {
                Button("Send") { let text = typed; Task { await parse(text) } }
                    .disabled(typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        case .working(let heard):
            Section {
                if let heard { quote(heard) }
                HStack(spacing: 12) { ProgressView(); Text("Working out what you ate…").foregroundStyle(Tone.ink) }
            } footer: { Text("Usually a few seconds.") }
        case .draft(let d):
            draftContent(d)
        case .failed(let message):
            ContentUnavailableView {
                Label("Couldn’t log that", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                if let retry { PillButton(title: "Retry", symbol: "arrow.clockwise", prominent: true) { Task { await retry() } } }
                PillButton(title: "Record again", symbol: "mic") { Task { await record() } }
                PillButton(title: "Type instead", symbol: "keyboard") { phase = .typing }
            }
            .listRowBackground(Color.clear)
        }
    }

    @ViewBuilder private func draftContent(_ d: VoiceDraft) -> some View {
        Section { quote(d.transcript.components(separatedBy: "\n")[0]) }
        if let question = d.question {
            Section {
                Text(question).foregroundStyle(Tone.ink)
                if question.contains("couldn't find") {
                    Button("Add ingredient", systemImage: "plus") { addingIngredient = true }
                }
            } header: { Text("Needs an answer").textCase(nil) }
        }
        ForEach(FoodCategory.allCases) { category in
            let entries = d.entries.filter { $0.category == category }
            if !entries.isEmpty {
                Section {
                    ForEach(Array(entries.enumerated()), id: \.offset) { PreviewRow(entry: $0.element) }
                } header: { Text(category.title).textCase(nil) }
            }
        }
        Section {
            HStack {
                TextField(d.question == nil ? "Change something, e.g. make it 150 grams" : "Your answer",
                          text: $answer, axis: .vertical)
                if busy { ProgressView() } else {
                    Button("Send", systemImage: "arrow.up.circle.fill") { let text = answer; Task { await reply(d, text) } }
                        .labelStyle(.iconOnly).font(.title2).foregroundStyle(Tone.moss)
                        .disabled(answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        } footer: { Text("Use the keyboard’s mic to answer by voice.") }
        if let error {
            Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Tone.signal) }
        }
    }

    private func confirmBar(_ d: VoiceDraft) -> some View {
        HStack {
            let kcal = d.entries.reduce(0) { $0 + $1.kcal }
            if d.status == "pending" && !d.entries.isEmpty {
                Text("\(d.entries.count) \(d.entries.count == 1 ? "item" : "items") · \(Food.number(kcal)) kcal")
                    .font(.subheadline).foregroundStyle(Tone.ink2)
                Spacer()
                PillButton(title: "Confirm", prominent: true, busy: busy) { Task { await confirm(d) } }.disabled(busy)
            } else {
                Text("Answer the question to log these.").font(.subheadline).foregroundStyle(Tone.ink2)
                Spacer()
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .background(Tone.surface)
    }

    private func quote(_ text: String) -> some View {
        Text("“\(text)”").font(.title3).foregroundStyle(Tone.ink)
    }

    private func clock(_ t: TimeInterval) -> String { String(format: "%d:%02d", Int(t) / 60, Int(t) % 60) }

    // MARK: Recording

    private func start() async {
        #if AIR_DIAGNOSTICS
        // --food-voice-text "<transcript>": skip the microphone (simulator screenshots).
        let arguments = ProcessInfo.processInfo.arguments
        if let i = arguments.firstIndex(of: "--food-voice-text"), arguments.count > i + 1 { await parse(arguments[i + 1]); return }
        #endif
        await record()
    }

    /// Records until Stop and send, or the limit, which sends by itself.
    private func record() async {
        phase = .recording; elapsed = 0; retry = nil
        guard await AVAudioApplication.requestRecordPermission() else {
            phase = .failed("Microphone access is off. Turn it on in Settings, or type instead."); return
        }
        // Off the main thread: starting the audio queue can block for a moment.
        guard let r = try? await Task.detached(operation: { try Self.startRecorder() }).value else {
            phase = .failed("Couldn’t start the microphone. Type instead."); return
        }
        if Task.isCancelled { r.stop(); return }
        recorder = r
        while let r = recorder, r.isRecording, !Task.isCancelled {
            elapsed = r.currentTime
            if elapsed >= Self.limit { await send(); return }
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    /// 16 kHz mono 16-bit PCM WAV, as /voice/parse wants.
    nonisolated private static func startRecorder() throws -> AVAudioRecorder {
        // playAndRecord + mixWithOthers so KeepAlive’s silent playback isn’t interrupted.
        try AVAudioSession.sharedInstance().setCategory(.playAndRecord, options: [.mixWithOthers, .defaultToSpeaker])
        try AVAudioSession.sharedInstance().setActive(true)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("food-voice.wav")
        let r = try AVAudioRecorder(url: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        ])
        guard r.record() else { throw CocoaError(.fileWriteUnknown) }
        return r
    }

    private func stopRecording() {
        recorder?.stop(); recorder = nil
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])   // KeepAlive’s category
    }

    private func send() async {
        guard let url = recorder?.url else { return }
        stopRecording()
        guard let wav = try? Data(contentsOf: url) else { phase = .failed("The recording was lost. Try again."); return }
        await parse(nil) { try await FoodAPI.parseVoice(wav: wav, date: date) }
    }

    // MARK: API

    private func parse(_ text: String) async {
        await parse(text) { try await FoodAPI.parseVoice(transcript: text, date: date) }
    }

    private func parse(_ heard: String?, _ call: @escaping () async throws -> VoiceDraft) async {
        retry = { await parse(heard, call) }
        phase = .working(heard)
        do { phase = .draft(try await call()) } catch { if let m = APIError.message(for: error) { phase = .failed(m) } }
    }

    private func reply(_ d: VoiceDraft, _ text: String) async {
        busy = true; error = nil
        defer { busy = false }
        do { phase = .draft(try await FoodAPI.replyVoice(d.draftId, answer: text)); answer = "" }
        catch { self.error = APIError.message(for: error) }
    }

    /// Idempotent on the server, so a retry after a timeout never double-logs.
    private func confirm(_ d: VoiceDraft) async {
        busy = true; error = nil
        defer { busy = false }
        do { _ = try await FoodAPI.confirmVoice(d.draftId); dismiss() } catch { self.error = APIError.message(for: error) }
    }
}

private struct PreviewRow: View {
    let entry: EntryPreview
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(entry.displayName).foregroundStyle(Tone.ink)
                HStack(spacing: 12) {
                    Text(amount).foregroundStyle(Tone.moss)
                    macro("P", entry.protein); macro("C", entry.carbs); macro("F", entry.fat)
                }
                .font(.subheadline).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 0) {
                Text(Food.number(entry.kcal)).monospacedDigit().foregroundStyle(Tone.ink)
                Text("kcal").font(.caption).foregroundStyle(Tone.ink2)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var amount: String {
        let grams = entry.grams.map { "\(Food.number($0)) g" } ?? ""
        return entry.kind == "meal" ? "Your meal · \(grams)" : grams
    }

    private func macro(_ letter: String, _ value: Double) -> some View {
        (Text(letter).font(.caption.weight(.bold)).foregroundStyle(Tone.ink2) + Text(" \(Food.number(value))g").foregroundStyle(Tone.ink))
            .monospacedDigit()
    }
}
