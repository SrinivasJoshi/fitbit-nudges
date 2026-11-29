import Foundation

// Fixed calendar so tests are deterministic regardless of the host machine.
var cal = Calendar(identifier: .gregorian)
let tz = TimeZone(identifier: "America/New_York")!
// init block runs below in main.

func date(_ s: String, _ c: Calendar) -> Date {
    let f = DateFormatter(); f.calendar = c; f.timeZone = c.timeZone
    f.dateFormat = "yyyy-MM-dd HH:mm"; return f.date(from: s)!
}
func weekdayName(_ d: Date, _ c: Calendar) -> String {
    let f = DateFormatter(); f.calendar = c; f.timeZone = c.timeZone
    f.dateFormat = "EEE yyyy-MM-dd HH:mm"; return f.string(from: d)
}

@main struct CustomAlarmTests {
    static func main() {
        cal.timeZone = tz
        // 2026-11-21 is a Saturday.
        precondition(weekdayName(date("2026-11-21 09:00", cal), cal).hasPrefix("Sat"), "date fixture sanity")

        // --- bit mapping: Monday=0 … Sunday=6 ---
        precondition(CustomAlarm.bitIndex(forWeekday: 2) == 0, "Monday -> bit0")
        precondition(CustomAlarm.bitIndex(forWeekday: 1) == 6, "Sunday -> bit6")
        precondition(CustomAlarm.weekdays == 31 && CustomAlarm.weekends == 96 && CustomAlarm.everyDay == 127)

        // --- nextFire: later today ---
        let now = date("2026-11-21 08:00", cal) // Saturday 08:00
        let everyDay9 = CustomAlarm(hour: 9, minute: 0, days: .init(127), kind: .nudge)
        precondition(CustomAlarmEngine.nextFire(everyDay9, after: now, calendar: cal) == date("2026-11-21 09:00", cal), "same-day fire")

        // --- nextFire: time already passed today -> tomorrow (also an every-day entry) ---
        let afterNine = date("2026-11-21 09:30", cal)
        precondition(CustomAlarmEngine.nextFire(everyDay9, after: afterNine, calendar: cal) == date("2026-11-22 09:00", cal), "roll to next day")

        // --- nextFire: weekdays-only skips the weekend ---
        let weekday8 = CustomAlarm(hour: 8, minute: 0, days: CustomAlarm.weekdays, kind: .alarm)
        // Saturday 08:00 "now" — next weekday occurrence is Monday 08:00
        precondition(CustomAlarmEngine.nextFire(weekday8, after: now, calendar: cal) == date("2026-11-23 08:00", cal), "weekdays skip weekend -> Monday")

        // --- nextFire: weekends-only from a Saturday morning fires same day ---
        let weekend10 = CustomAlarm(hour: 10, minute: 0, days: CustomAlarm.weekends, kind: .alarm)
        precondition(CustomAlarmEngine.nextFire(weekend10, after: now, calendar: cal) == date("2026-11-21 10:00", cal), "weekend same-day")

        // --- nextFire: disabled / no days / bad time -> nil ---
        precondition(CustomAlarmEngine.nextFire(CustomAlarm(hour: 9, minute: 0, days: 127, kind: .nudge, enabled: false), after: now, calendar: cal) == nil, "disabled -> nil")
        precondition(CustomAlarmEngine.nextFire(CustomAlarm(hour: 9, minute: 0, days: 0, kind: .nudge), after: now, calendar: cal) == nil, "no days -> nil")

        // --- nextFire: exactly-now is NOT the next fire (strictly after) ---
        precondition(CustomAlarmEngine.nextFire(everyDay9, after: date("2026-11-21 09:00", cal), calendar: cal) == date("2026-11-22 09:00", cal), "strictly after now")

        // --- desiredNativeAlarms: picks soonest N, ignores nudges, respects capacity ---
        let a1 = CustomAlarm(hour: 9, minute: 0, days: 127, kind: .alarm)   // Sat 09:00
        let a2 = CustomAlarm(hour: 7, minute: 0, days: 127, kind: .alarm)   // next Sun 07:00? no, Sat 07:00 passed? now=08:00 so Sun 07:00
        let a3 = CustomAlarm(hour: 23, minute: 0, days: 127, kind: .alarm)  // Sat 23:00
        let nudge = CustomAlarm(hour: 8, minute: 30, days: 127, kind: .nudge)
        let entries = [a1, a2, a3, nudge]
        // next fires from Sat 08:00: a1 Sat09:00, a3 Sat23:00, a2 Sun07:00
        let top2 = CustomAlarmEngine.desiredNativeAlarms(entries, now: now, capacity: 2, calendar: cal)
        precondition(top2.count == 2, "capacity honored")
        precondition(top2[0].id == a1.id && top2[1].id == a3.id, "soonest-first ordering, nudge excluded")
        let all = CustomAlarmEngine.desiredNativeAlarms(entries, now: now, capacity: 8, calendar: cal)
        precondition(all.count == 3 && all.map(\.id) == [a1.id, a3.id, a2.id], "all three alarms, ordered")
        precondition(CustomAlarmEngine.desiredNativeAlarms(entries, now: now, capacity: 0, calendar: cal).isEmpty, "no capacity -> empty")

        // --- dueNudges: fresh fire in a short poll window buzzes once ---
        let nm = CustomAlarm(hour: 8, minute: 30, days: 127, kind: .nudge)
        let due1 = CustomAlarmEngine.dueNudges([nm], since: date("2026-11-21 08:29", cal), now: date("2026-11-21 08:31", cal), delivered: [], calendar: cal)
        precondition(due1.count == 1 && !due1[0].stale, "fresh nudge due once, not stale")
        let key = due1[0].key
        // Already delivered -> nothing.
        precondition(CustomAlarmEngine.dueNudges([nm], since: date("2026-11-21 08:29", cal), now: date("2026-11-21 08:31", cal), delivered: [key], calendar: cal).isEmpty, "delivered key dedups")
        // Window that doesn't include 08:30 -> nothing.
        precondition(CustomAlarmEngine.dueNudges([nm], since: date("2026-11-21 08:31", cal), now: date("2026-11-21 08:32", cal), delivered: [], calendar: cal).isEmpty, "outside window")
        // Alarm-kind entries are never nudges.
        precondition(CustomAlarmEngine.dueNudges([CustomAlarm(hour: 8, minute: 30, days: 127, kind: .alarm)], since: date("2026-11-21 08:29", cal), now: date("2026-11-21 08:31", cal), delivered: [], calendar: cal).isEmpty, "alarm kind not a nudge")

        // --- staleness: a fire older than the lateness budget is flagged stale ---
        let staleDue = CustomAlarmEngine.dueNudges([nm], since: date("2026-11-21 08:00", cal), now: date("2026-11-21 08:40", cal), delivered: [], calendar: cal)
        precondition(staleDue.count == 1 && staleDue[0].stale, "10-min-late fire is stale (journal, do not buzz)")

        // --- dueNudges: window spanning midnight catches the 00:05 fire, fresh ---
        let mid = CustomAlarm(hour: 0, minute: 5, days: 127, kind: .nudge)
        let spanDue = CustomAlarmEngine.dueNudges([mid], since: date("2026-11-20 23:59", cal), now: date("2026-11-21 00:06", cal), delivered: [], calendar: cal)
        precondition(spanDue.count == 1 && !spanDue[0].stale, "midnight-spanning window finds the fresh 00:05 fire")

        // --- lead: a nudge triggers NUDGE_LEAD (5 s) early; key stays the nominal minute ---
        let at830 = date("2026-11-21 08:30", cal)
        let early = CustomAlarmEngine.dueNudges([nm], since: at830.addingTimeInterval(-10), now: at830.addingTimeInterval(-4), delivered: [], calendar: cal)
        precondition(early.count == 1 && early[0].fire == at830 && early[0].key == key, "triggers 5 s early with the nominal key")
        precondition(CustomAlarmEngine.dueNudges([nm], since: at830.addingTimeInterval(-10), now: at830.addingTimeInterval(-6), delivered: [], calendar: cal).isEmpty, "not before the lead")
        precondition(CustomAlarmEngine.dueNudges([nm], since: at830.addingTimeInterval(-4), now: at830.addingTimeInterval(60), delivered: [], calendar: cal).isEmpty, "a window after the early trigger doesn't repeat it")
        let midnight = CustomAlarm(hour: 0, minute: 0, days: 127, kind: .nudge)
        let at0 = date("2026-11-21 00:00", cal)
        let preMid = CustomAlarmEngine.dueNudges([midnight], since: at0.addingTimeInterval(-10), now: at0.addingTimeInterval(-3), delivered: [], calendar: cal)
        precondition(preMid.count == 1 && preMid[0].fire == at0, "00:00 nudge triggers from the evening before")

        // --- catch-up after hours offline: all found, all stale (burst suppressed) ---
        let m2 = CustomAlarm(hour: 12, minute: 0, days: 127, kind: .nudge)
        let catchDue = CustomAlarmEngine.dueNudges([nm, m2], since: date("2026-11-20 06:00", cal), now: date("2026-11-21 13:00", cal), delivered: [], calendar: cal)
        // Fri 08:30, Fri 12:00, Sat 08:30, Sat 12:00 -> 4, oldest first, every one stale
        precondition(catchDue.count == 4, "catch-up finds all missed")
        precondition(catchDue.map(\.fire) == catchDue.map(\.fire).sorted(), "oldest first")
        precondition(catchDue.allSatisfy { $0.stale }, "all missed nudges stale -> no buzz burst on relaunch")

        // --- reconcile: create missing, delete owned-but-unwanted, keep user's own ---
        let s9 = SlotKey(hour: 9, minute: 0, days: 127)
        let s7 = SlotKey(hour: 7, minute: 0, days: 127)
        let sUser = SlotKey(hour: 6, minute: 15, days: 31) // user's own, app doesn't own it
        let desiredA = [CustomAlarm(hour: 9, minute: 0, days: 127, kind: .alarm)]
        let ownedSet: Set<SlotKey> = [s9, s7] // app owns 9:00 and 7:00 slots (its entries, present or rotated out)
        // Band currently holds: 7:00 (owned, not desired -> delete), user's 6:15 (keep), nothing at 9:00 (create)
        let rec = CustomAlarmEngine.reconcile(desired: desiredA, current: [s7, sUser], owned: ownedSet)
        precondition(rec.delete == [s7], "deletes owned slot that is no longer desired")
        precondition(rec.create.count == 1 && rec.create[0].slot == s9, "creates the desired missing slot")
        // User's own slot is never deleted even though not desired.
        precondition(!rec.delete.contains(sUser), "never deletes a slot the app doesn't own")
        // Idempotent: desired already present and owned -> no change.
        let rec2 = CustomAlarmEngine.reconcile(desired: desiredA, current: [s9, sUser], owned: ownedSet)
        precondition(rec2.create.isEmpty && rec2.delete.isEmpty, "no-op when band already matches")
        // Dedup: two entries, same slot, only one create.
        let dupDesired = [CustomAlarm(hour: 9, minute: 0, days: 127, kind: .alarm), CustomAlarm(hour: 9, minute: 0, days: 127, kind: .alarm)]
        precondition(CustomAlarmEngine.reconcile(desired: dupDesired, current: [], owned: ownedSet).create.count == 1, "dedups identical slots")
        // Orphan: the user deleted the 7:00 entry, so it's gone from `desired`, but the
        // persistent ledger still owns s7, so reconcile clears it from the band.
        let orphanRec = CustomAlarmEngine.reconcile(desired: [], current: [s7, sUser], owned: [s7])
        precondition(orphanRec.delete == [s7] && orphanRec.create.isEmpty, "ledger-owned orphan slot is cleared from the band")

        // --- round-trip: CustomAlarm Codable survives encode/decode ---
        let original = CustomAlarm(hour: 22, minute: 30, days: CustomAlarm.weekends, kind: .alarm, enabled: false, label: "Night")
        let data = try! JSONEncoder().encode([original])
        let back = try! JSONDecoder().decode([CustomAlarm].self, from: data)
        precondition(back == [original], "CustomAlarm round-trips through JSON")

        print("PASS: bit mapping, nextFire, rotation ranking+capacity, nudge due/dedupe/staleness/midnight/catch-up-suppression, reconcile create/delete/keep-user/orphan-ledger/dedup, Codable round-trip")
    }
}
