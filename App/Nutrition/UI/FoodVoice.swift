import AVFoundation
import SwiftUI

/// Speak what you ate → parse → (answer questions) → confirm. Nothing is logged until Confirm.
struct FoodVoiceScreen: View {
    let state: DayState
    var handoff: FoodVoiceHandoff?   // a recording started by holding + on Today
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
    @State private var levels = [CGFloat](repeating: 0, count: 32)   // mic level, 0…1, newest last
    @Environment(\.scenePhase) private var scene

    private enum Phase { case recording, typing, working(String?), draft(VoiceDraft), failed(String) }

    var body: some View {
        NavigationStack {
            List {
                Group { content }.listRowBackground(Tone.surface)
            }
            .sheetChrome(draft == nil ? "Logging by voice" : "Check and log", cancelTitle: draft == nil ? "Cancel" : "Discard", cancel: { dismiss() })
            .safeAreaInset(edge: .bottom) {
                if let draft { confirmBar(draft) } else if case .recording = phase { recordingButtons }
            }
            .sheet(isPresented: $addingIngredient) {
                FoodIngredientForm(original: nil) { added in
                    if let draft { Task { await reply(draft, "I added \(added.name).") } }
                }
            }
            .task { await start() }
            .onDisappear { stopRecording() }
            // Leaving the app mid-recording stops the mic and closes the sheet.
            .onChange(of: scene) { _, now in if now == .background, case .recording = phase { stopRecording(); dismiss() } }
        }
    }

    private var draft: VoiceDraft? { if case .draft(let d) = phase { d } else { nil } }
    private var date: String { state.date }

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
            }
        case .typing:
            Section {
                TextField("100 grams of paneer for lunch", text: $typed, axis: .vertical).lineLimit(2...6)
            } header: { Text("What did you eat?") }
            Section {
                PillButton(title: "Send", symbol: "arrow.up", prominent: true, fill: true) { let text = typed; Task { await parse(text) } }
                    .disabled(typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        case .working(let heard):
            Section {
                if let heard { quote(heard) }
                Label("Working out what you ate…", systemImage: "sparkles").foregroundStyle(Tone.ink).breathing()
            }
        case .draft(let d):
            draftContent(d)
        case .failed(let message):
            ContentUnavailableView {
                Label("Couldn’t log that", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                VStack(spacing: Space.m) {
                    if let retry { PillButton(title: "Retry", symbol: "arrow.clockwise", prominent: true, fill: true) { Task { await retry() } } }
                    PillButton(title: "Record again", symbol: "mic", fill: true) { Task { await record() } }
                    PillButton(title: "Type instead", symbol: "keyboard", fill: true) { phase = .typing }
                }
                .frame(maxWidth: Size.actionColumn)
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
                // The server only sends question text, so the common ones get one-tap answers.
                if question.contains("breakfast, lunch, snacks or dinner") {
                    chips(FoodCategory.allCases.map { ($0.title, $0.title, false) }, d)
                }
                if question.contains("(half, full, or grams)") { chips([("Half", "Half", false), ("Full", "Full", false)], d) }
            } header: { Text("Needs an answer") }
        }
        ForEach(FoodCategory.allCases) { category in
            let entries = d.entries.filter { $0.category == category }
            if !entries.isEmpty {
                Section {
                    ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                        VStack(alignment: .leading, spacing: Space.m) {
                            FoodMacroRow(note: amount(entry), protein: entry.protein, carbs: entry.carbs, fat: entry.fat, kcal: entry.kcal) {
                                Text(entry.displayName)
                            }
                            if entry.kind == "meal" {   // portion picker, sent as a correction
                                chips(Self.portions.map { label, words, fraction in
                                    (label, "Make the \(entry.displayName) \(words).", (entry.portionFraction ?? 1) == fraction)
                                }, d)
                            }
                        }
                    }
                } header: { Text(category.title) }
            }
        }
        Section {
            HStack {
                TextField(d.question == nil ? "Change something, e.g. make it 150 grams" : "Your answer",
                          text: $answer, axis: .vertical)
                Button("Send", systemImage: "arrow.up.circle.fill") { let text = answer; Task { await reply(d, text) } }
                    .labelStyle(.iconOnly).font(.title2).foregroundStyle(Tone.moss)
                    .frame(minWidth: Size.hit, minHeight: Size.hit).contentShape(Rectangle())
                    .buttonStyle(.borderless)
                    .disabled(busy || answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .breathing(busy)   // sending the answer
            }
        } footer: { FoodHint("Use the keyboard’s mic to answer by voice.") }
        if let error {
            Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Tone.signal) }
        }
    }

    private func amount(_ entry: EntryPreview) -> String {
        let grams = entry.grams.map { "\(Food.number($0)) g" } ?? ""
        return entry.kind == "meal" ? "Your meal · \(grams)" : grams
    }

    private static let portions = [("½", "half a portion", 0.5), ("1", "one portion", 1.0), ("1½", "one and a half portions", 1.5)]

    /// One-tap replies: (label, what to send, already picked). More than three wrap into two columns so none is cut off.
    @ViewBuilder private func chips(_ options: [(String, String, Bool)], _ d: VoiceDraft) -> some View {
        let wide = options.count > 3
        let buttons = ForEach(options, id: \.0) { label, text, picked in
            // Picked stays bright (it's the selection); tapping it again does nothing.
            PillButton(title: label, prominent: picked, fill: wide) { if !picked { Task { await reply(d, text) } } }
                .disabled(busy)
                .accessibilityAddTraits(picked ? .isSelected : [])
        }
        if wide {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.m), GridItem(.flexible())], spacing: Space.m) { buttons }
        } else {
            HStack(spacing: Space.m) { buttons }
        }
    }

    /// Pinned to the bottom while recording, within thumb reach.
    private var recordingButtons: some View {
        VStack(spacing: Space.m) {
            PillButton(title: "Stop and send", symbol: "arrow.up", prominent: true, fill: true) { Task { await send() } }
                .disabled(recorder == nil)
            PillButton(title: "Type instead", symbol: "keyboard", fill: true) { stopRecording(); phase = .typing }
        }
        .padding(.horizontal, Space.xxl).padding(.bottom, Space.l)
    }

    private func confirmBar(_ d: VoiceDraft) -> some View {
        HStack {
            let kcal = d.entries.reduce(0) { $0 + $1.kcal }
            if d.status == "pending" && !d.entries.isEmpty {
                Text("\(d.entries.count) \(d.entries.count == 1 ? "item" : "items") · \(Food.number(kcal)) kcal")
                    .font(.subheadline).foregroundStyle(Tone.ink2)
                Spacer()
                PillButton(title: "Confirm", prominent: true) { confirm(d) }.disabled(busy)
            } else {
                Text("Answer the question to log these.").font(.subheadline).foregroundStyle(Tone.ink2)
                Spacer()
            }
        }
        .padding(.horizontal, Space.xxl).padding(.vertical, Space.l)
        .background(Tone.surface)
    }

    private func quote(_ text: String) -> some View {
        Text("“\(text)”").font(.title3).foregroundStyle(Tone.ink)
    }

    // MARK: Recording

    private func start() async {
        #if AIR_DIAGNOSTICS
        // --food-voice-text "<transcript>": skip the microphone (simulator screenshots).
        let arguments = ProcessInfo.processInfo.arguments
        if let i = arguments.firstIndex(of: "--food-voice-text"), arguments.count > i + 1 { await parse(arguments[i + 1]); return }
        #endif
        switch handoff {
        case .send(let r)?: recorder = r; await send()
        case .keep(let r)?: recorder = r; await listen(kept: true)
        case nil: await record()
        }
    }

    /// Records until Stop and send, a pause after speaking, or the limit (see listen).
    private func record() async {
        phase = .recording; elapsed = 0; retry = nil; levels = levels.map { _ in 0 }
        guard await AVAudioApplication.requestRecordPermission() else {
            phase = .failed("Microphone access is off. Turn it on in Settings, or type instead."); return
        }
        // Off the main thread: starting the audio queue can block for a moment.
        guard let r = try? await Task.detached(operation: { try Self.startRecorder() }).value else {
            phase = .failed("Couldn’t start the microphone. Type instead."); return
        }
        if Task.isCancelled { Self.stop(r); return }
        recorder = r
        await listen()
    }

    /// Sends after a pause once you've spoken, or at the limit; closes if nothing is said.
    /// kept: handed over from a hold on Today, which may already hold speech, so silence sends instead of closing.
    private func listen(kept: Bool = false) async {
        var heard = false
        var loud = 0   // ticks in a row above the speech level
        var noise: Float?   // the room, in dB: a running average of the quiet ticks
        var lastSound = recorder?.currentTime ?? 0
        while let r = recorder, r.isRecording, !Task.isCancelled {
            elapsed = r.currentTime
            r.updateMeters()
            let db = r.averagePower(forChannel: 0)
            let room = noise ?? db
            let above = db - room
            levels = Array(levels.dropFirst()) + [CGFloat(min(max(above / 30, 0), 1))]   // 0…30 dB over the room → 0…1
            if above > VoiceTuning.speechAboveRoom { loud += 1; lastSound = elapsed } else { loud = 0; noise = room * 0.95 + db * 0.05 }
            if loud >= VoiceTuning.speechTicks { heard = true }
            let quiet = elapsed - lastSound
            if elapsed >= VoiceTuning.limit || (heard && quiet >= VoiceTuning.pause) { await send(); return }
            if !heard && quiet >= VoiceTuning.idle {
                if kept { await send() } else { stopRecording(); dismiss() }
                return
            }
            try? await Task.sleep(for: VoiceTuning.tick)
        }
    }

    /// 16 kHz mono 16-bit PCM WAV, as /voice/parse wants.
    nonisolated static func startRecorder() throws -> AVAudioRecorder {
        // playAndRecord + mixWithOthers so KeepAlive’s silent playback isn’t interrupted.
        try AVAudioSession.sharedInstance().setCategory(.playAndRecord, options: [.mixWithOthers, .defaultToSpeaker])
        try AVAudioSession.sharedInstance().setActive(true)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("food-voice.wav")
        let r = try AVAudioRecorder(url: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        ])
        r.isMeteringEnabled = true   // the waveform and the pause detection
        guard r.record() else { throw CocoaError(.fileWriteUnknown) }
        return r
    }

    private func stopRecording() { Self.stop(recorder); recorder = nil }

    static func stop(_ r: AVAudioRecorder?) {
        r?.stop()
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

    /// Optimistic: closes at once and Today shows the entries while they save (DayState.apply).
    /// Idempotent on the server, so a retry after a timeout never double-logs.
    private func confirm(_ d: VoiceDraft) {
        let entries = d.entries.map { e in
            LogEntry.pending(date: e.logDate, category: e.category, kind: e.kind, mealId: e.mealId, name: e.displayName,
                             fraction: e.portionFraction, grams: e.grams,
                             totals: NutrientTotals(kcal: e.kcal, protein: e.protein, carbs: e.carbs, fat: e.fat, fibre: e.fibre),
                             items: e.items.enumerated().map { n, i in
                                 LogEntryItem(id: "\(n)", entryId: "", ingredientId: i.ingredientId, grams: i.grams, kcal: i.kcal,
                                              protein: i.protein, carbs: i.carbs, fat: i.fat, fibre: i.fibre)
                             })
        }
        state.apply({ day in entries.forEach { day.put($0) } }) { _ = try await FoodAPI.confirmVoice(d.draftId) }
        dismiss()
    }
}

/// Live mic level as bars, newest on the right.
struct Waveform: View {
    let levels: [CGFloat]
    private static let height: CGFloat = 56
    var body: some View {
        HStack(spacing: Space.xs) {
            ForEach(levels.indices, id: \.self) { i in
                Capsule().fill(Tone.moss).frame(width: Space.xs, height: max(Space.xs, levels[i] * Self.height))
            }
        }
        .frame(height: Self.height)
        .accessibilityHidden(true)
    }
}

/// What holding + on Today hands to the voice sheet when the finger lifts.
enum FoodVoiceHandoff { case send(AVAudioRecorder), keep(AVAudioRecorder) }

/// Hold + on Today: records while held. Let go sends, slide up locks (keeps recording in the sheet),
/// slide left cancels. A press shorter than the hold delay is a tap.
@MainActor @Observable final class FoodVoiceHold {
    enum Release { case tap, cancel, voice(FoodVoiceHandoff?) }   // voice(nil): the mic wasn't ready; the sheet records itself
    private(set) var since: Date?   // listening since; drives the overlay on Today
    var drag = CGSize.zero
    private(set) var pressed = false
    private var presses = 0   // so a late start from an earlier press is ignored
    private var recorder: AVAudioRecorder?
    private var failed = false   // no permission or no mic: the sheet shows why

    var locking: Bool { drag.height < -VoiceTuning.dragCommit }
    var cancelling: Bool { !locking && drag.width < -VoiceTuning.dragCommit }

    func press() {
        guard !pressed else { return }
        pressed = true; drag = .zero; presses += 1
        let press = presses
        Task {
            try? await Task.sleep(for: VoiceTuning.holdDelay)
            guard pressed, press == presses else { return }
            since = .now
            guard await AVAudioApplication.requestRecordPermission(),
                  let r = try? await Task.detached(operation: { try FoodVoiceScreen.startRecorder() }).value else { if press == presses { failed = true }; return }
            if pressed, press == presses { recorder = r } else { FoodVoiceScreen.stop(r) }   // let go while the mic was starting
        }
    }

    func release(cancel: Bool = false) -> Release {
        defer { pressed = false; since = nil; recorder = nil; failed = false }
        guard since != nil else { return .tap }
        // Cancelled, or let go while the mic was still starting (the start then stops it).
        if cancel || cancelling || (recorder == nil && !failed) { FoodVoiceScreen.stop(recorder); return .cancel }
        return .voice(recorder.map { locking ? .keep($0) : .send($0) })
    }

    #if AIR_DIAGNOSTICS
    /// --food-open voice-hold: the holding overlay without a microphone (simulator screenshots).
    func preview() { pressed = true; since = .now }
    #endif
}
