import Foundation
import Combine

/// Drives **Custom Nudges**: unlimited user reminders beyond the band's 8 alarm
/// slots. Two jobs:
///   • Nudges — the phone fires a short `.nudge` buzz at each due time.
///   • Alarms — keeps the band's slots filled with the soonest upcoming `.alarm`
///     entries, rotating them every `REFILL_INTERVAL` so more than 8 can exist.
///
/// All band work goes through `BandConnection.run` and `AlertCenter.buzz`, so it
/// serialises with the existing call and step alerts instead of racing them.
/// Background nudges rely on the existing "Keep Pebble running" runtime; in the
/// foreground they always work.
final class CustomAlarmCenter: ObservableObject {
    @Published private(set) var lastRefill: Date?
    @Published private(set) var nextNudge: Date?
    @Published private(set) var lastMessage: String?
    /// When a "Nudge in 1 min" test is armed, its fire time (for the UI).
    @Published private(set) var pendingTest: Date?

    private weak var library: AppStore?
    private weak var band: BandConnection?
    private weak var alerts: AlertCenter?
    private var pollTimer: Timer?
    private var refillTimer: Timer?
    /// One-shot timer armed for the exact next nudge time; the 60 s poll is the safety net.
    private var exactTimer: Timer?
    // Start one lateness budget in the past so a just-missed nudge still buzzes at launch.
    private var lastNudgeCheck = Date().addingTimeInterval(-MAX_NUDGE_LATENESS)
    private var refilling = false
    private var refillAgain = false

    func bind(library: AppStore, band: BandConnection, alerts: AlertCenter) {
        guard self.library == nil else { return }
        self.library = library; self.band = band; self.alerts = alerts
        start()
    }

    private var entries: [CustomAlarm] { library?.data.customAlarms ?? [] }
    private var hasActiveNudge: Bool { entries.contains { $0.enabled && $0.kind == .nudge && $0.days != 0 } }
    private var hasActiveAlarm: Bool { entries.contains { $0.enabled && $0.kind == .alarm && $0.days != 0 } }
    private var hasOwnedSlots: Bool { !(library?.data.ownedBandSlots.isEmpty ?? true) }

    /// Launch and settings-change entry point: re-arm timers and reconcile once.
    func start() {
        guard let library, !library.preview else { return }
        scheduleNudgePoll()
        scheduleRefill()
        if hasActiveAlarm || hasOwnedSlots { reconcileBand() }
    }

    /// Foreground entry point: catch nudges due since we were last awake, re-arm,
    /// and reconcile only if the last refill is getting old.
    func resume() {
        guard let library, !library.preview else { return }
        fireDueNudges()
        scheduleRefill()
        let stale = lastRefill.map { Date().timeIntervalSince($0) > REFILL_INTERVAL / 2 } ?? true
        if stale, hasActiveAlarm || hasOwnedSlots { reconcileBand() }
    }

    // MARK: Nudges

    /// Soonest nominal nudge time whose early trigger (`fire - NUDGE_LEAD`) is still ahead.
    private func soonestNudgeFire() -> Date? {
        let after = Date().addingTimeInterval(NUDGE_LEAD)
        return entries.filter { $0.kind == .nudge }
            .compactMap { CustomAlarmEngine.nextFire($0, after: after) }.min()
    }

    private func scheduleNudgePoll() {
        pollTimer?.invalidate(); pollTimer = nil
        armExactTimer()
        guard hasActiveNudge else { return }
        // A minute's cadence sits inside the lateness budget; the poll both buzzes
        // due nudges and keeps `nextNudge` fresh for the UI.
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.fireDueNudges() }
        RunLoop.main.add(timer, forMode: .common); pollTimer = timer
    }

    private func fireDueNudges() {
        guard let library, let alerts, !library.preview else { return }
        let now = Date()
        let due = CustomAlarmEngine.dueNudges(entries, since: lastNudgeCheck, now: now, delivered: library.data.customDeliveredKeys)
        lastNudgeCheck = now
        armExactTimer()
        guard !due.isEmpty else { return }
        // Journal every occurrence first (fresh and stale) so none ever repeats,
        // and prune receipts older than two days.
        library.change { data in
            let known = Set(data.customNudgeReceipts.map(\.key))
            for d in due where !known.contains(d.key) {
                data.customNudgeReceipts.append(NudgeReceipt(key: d.key, date: now))
            }
            data.customNudgeReceipts.removeAll { now.timeIntervalSince($0.date) > 2 * 86400 }
        }
        // Buzz only the fresh ones; stale ones were missed while offline.
        let fresh = due.filter { !$0.stale }
        guard !fresh.isEmpty else { return }
        guard band?.keysReady == true else {
            lastMessage = "Nudge at \(fresh[0].entry.time) skipped · import the device key in Band → Device key"
            return
        }
        Task { @MainActor in
            for d in fresh {
                // The receipt is already journaled, so a dropped buzz would be lost
                // for good: retry while the nudge is still inside its lateness budget.
                var ok = await alerts.buzz(.nudge)
                while !ok, Date() < d.fire.addingTimeInterval(MAX_NUDGE_LATENESS) {
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                    ok = await alerts.buzz(.nudge)
                }
                self.lastMessage = ok ? "Nudge · \(d.entry.label.isEmpty ? d.entry.time : d.entry.label)"
                                      : "Band busy — nudge at \(d.entry.time) missed"
            }
        }
    }

    /// Arms a one-shot timer at the soonest nudge's early trigger time
    /// (`NUDGE_LEAD` before it) so the buzz lands on time instead of waiting
    /// for the next minute poll. `nextNudge` stays the nominal time for the UI.
    private func armExactTimer() {
        exactTimer?.invalidate(); exactTimer = nil
        nextNudge = soonestNudgeFire()
        guard let fire = nextNudge else { return }
        let timer = Timer(fire: fire.addingTimeInterval(-NUDGE_LEAD + 0.05), interval: 0, repeats: false) { [weak self] _ in self?.fireDueNudges() }
        RunLoop.main.add(timer, forMode: .common); exactTimer = timer
    }

    // MARK: Testing

    /// Buzzes the nudge pattern after `delay` seconds (0 = now), outside the
    /// schedule and unjournaled. For trying the feel and the locked-phone path.
    func testNudge(after delay: TimeInterval = 0) {
        guard let library, let alerts, !library.preview else { return }
        guard band?.keysReady == true else {
            lastMessage = "Device key needed · import it in Band → Device key"; return
        }
        let fireAt = Date().addingTimeInterval(delay)
        if delay > 0 { pendingTest = fireAt }
        Task { @MainActor in
            if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
            if delay > 0 && self.pendingTest != fireAt { return } // superseded
            self.pendingTest = nil
            let ok = await alerts.buzz(.nudge)
            self.lastMessage = ok ? "Test nudge delivered" : "Band unavailable · try again in a moment"
        }
    }

    // MARK: Alarm slot rotation

    private func scheduleRefill() {
        refillTimer?.invalidate(); refillTimer = nil
        // Owned slots alone keep the refill going, so deleting the last alarm while
        // out of range still clears it from the band later.
        guard hasActiveAlarm || hasOwnedSlots else { return }
        let timer = Timer(timeInterval: REFILL_INTERVAL, repeats: true) { [weak self] _ in self?.reconcileBand() }
        RunLoop.main.add(timer, forMode: .common); refillTimer = timer
    }

    private func reconcileBand() {
        guard let library, let band, !library.preview else { return }
        // A change made mid-sync runs once more when the current sync ends.
        guard !refilling else { refillAgain = true; return }
        refilling = true
        Task { @MainActor in
            defer {
                self.refilling = false
                if self.refillAgain { self.refillAgain = false; self.reconcileBand() }
            }
            guard band.keysReady else { self.lastMessage = "Alarms not sent · import the device key in Band → Device key"; return }
            guard await band.waitUntilIdle(seconds: 20), await band.run({ band.start() }) else {
                self.lastMessage = "Band unavailable · alarms will retry on the next refresh"; return
            }
            let now = Date()
            let entries = library.data.customAlarms
            let currentAlarms = band.alarms?.alarms ?? []
            let maximum = band.alarms?.maximum ?? 8
            let currentSlots = currentAlarms.map { SlotKey(hour: $0.hour, minute: $0.minute, days: $0.days) }
            // Forget claims for slots no longer on the band (e.g. a create claimed
            // up front that never landed), so a later user alarm there stays theirs.
            library.change { data in data.ownedBandSlots.removeAll { !currentSlots.contains($0) } }
            // We may remove only slots the ledger records as created by Pebble.
            // Everything else — even one matching a custom entry's time — is the
            // user's own alarm and is never deleted.
            let owned = Set(library.data.ownedBandSlots)
            let foreignCount = currentSlots.filter { !owned.contains($0) }.count
            let capacity = max(0, maximum - foreignCount)
            let desired = CustomAlarmEngine.desiredNativeAlarms(entries, now: now, capacity: capacity)
            let plan = CustomAlarmEngine.reconcile(desired: desired, current: currentSlots, owned: owned)
            // Deletes first — a create is rejected when the band is already full.
            // Each session must fully close before the next one can start.
            var allOK = true
            for slot in plan.delete {
                guard let target = band.alarms?.alarms.first(where: { $0.hour == slot.hour && $0.minute == slot.minute && $0.days == slot.days }) else { continue }
                if await band.waitUntilIdle(seconds: 20), await band.run({ band.delete(target) }) {
                    library.change { $0.ownedBandSlots.removeAll { $0 == slot } }
                } else { allOK = false }
            }
            for entry in plan.create {
                let draft = AlarmDraft(hour: entry.hour, minute: entry.minute, enabled: true, smartWake: false, days: entry.days)
                // Claim before sending: a create that ends in "Save needs checking" may
                // still have landed, and an unclaimed band alarm would ring forever.
                // The next reconcile drops the claim if the slot isn't on the band.
                library.change { if !$0.ownedBandSlots.contains(entry.slot) { $0.ownedBandSlots.append(entry.slot) } }
                if !(await band.waitUntilIdle(seconds: 20)) { allOK = false; continue }
                if !(await band.run({ band.create(draft) })) { allOK = false }
            }
            self.scheduleRefill()
            self.lastRefill = Date()
            self.lastMessage = allOK ? "Band alarms refreshed" : "Some alarms not sent · will retry on the next refresh"
        }
    }
}
