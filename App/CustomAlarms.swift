import Foundation

// MARK: - Custom Alarms (user-defined reminders beyond the band's 8-slot limit)
//
// Two delivery kinds share one schedule model:
//   .nudge  — the phone drives a 3 hard hits, each a burst of back-to-back intensity switches that auto-stops.
//             Unlimited; never uses a band alarm slot. Best-effort in background.
//   .alarm  — a native band alarm that fires on the band itself, reliably even
//             when the phone is asleep. Uses one of the band's slots; keeps
//             buzzing until dismissed. The planner rotates entries through the
//             free slots when there are more .alarm entries than slots.
//
// Weekday bits match the repo's native alarm convention: Monday = bit 0 …
// Sunday = bit 6 (days == 31 weekdays, 96 weekends, 127 every day).

/// How often the app reconnects to refill the band's alarm slots. One place.
let REFILL_INTERVAL: TimeInterval = 30 * 60

/// A nudge whose scheduled time is older than this is journaled but not buzzed,
/// so relaunching after hours offline never fires a burst of missed nudges.
let MAX_NUDGE_LATENESS: TimeInterval = 2 * 60

/// Nudges start this long before their scheduled time: the band takes about
/// this long from the trigger to a buzz you can feel. Alarms are native band
/// alarms with minute resolution and can't be shifted.
let NUDGE_LEAD: TimeInterval = 5

enum ScheduleKind: String, Codable, CaseIterable, Identifiable {
    case nudge, alarm
    var id: String { rawValue }
    var title: String { self == .nudge ? "Nudge" : "Alarm" }
}

struct CustomAlarm: Codable, Identifiable, Equatable {
    var id = UUID()
    var hour: Int
    var minute: Int
    /// Weekday bitmask, Monday = bit 0 … Sunday = bit 6. 0 means it never fires.
    var days: UInt8
    var kind: ScheduleKind
    var enabled: Bool = true
    var label: String = ""

    init(id: UUID = UUID(), hour: Int, minute: Int, days: UInt8, kind: ScheduleKind, enabled: Bool = true, label: String = "") {
        self.id = id; self.hour = hour; self.minute = minute
        self.days = days; self.kind = kind; self.enabled = enabled; self.label = label
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        hour = try c.decodeIfPresent(Int.self, forKey: .hour) ?? 0
        minute = try c.decodeIfPresent(Int.self, forKey: .minute) ?? 0
        days = try c.decodeIfPresent(UInt8.self, forKey: .days) ?? 0
        kind = try c.decodeIfPresent(ScheduleKind.self, forKey: .kind) ?? .nudge
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? ""
    }

    static let everyDay: UInt8 = 127, weekdays: UInt8 = 31, weekends: UInt8 = 96
    var time: String { String(format: "%02d:%02d", hour, minute) }

    /// Calendar weekday (1=Sun…7=Sat) to our Monday=0 bit index.
    static func bitIndex(forWeekday weekday: Int) -> Int { (weekday + 5) % 7 }
    func fires(onWeekday weekday: Int) -> Bool { days & (1 << CustomAlarm.bitIndex(forWeekday: weekday)) != 0 }
    var daysLabel: String {
        switch days {
        case 0: return "Never"
        case CustomAlarm.everyDay: return "Every day"
        case CustomAlarm.weekdays: return "Weekdays"
        case CustomAlarm.weekends: return "Weekends"
        default:
            let names = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
            return (0..<7).filter { days & (1 << $0) != 0 }.map { names[$0] }.joined(separator: " ")
        }
    }
}

enum CustomAlarmEngine {
    /// The next moment this entry fires strictly after `now`, or nil if it never
    /// does (disabled, no days, or an impossible time). Looks up to 8 days ahead.
    static func nextFire(_ a: CustomAlarm, after now: Date, calendar: Calendar = .current) -> Date? {
        guard a.enabled, a.days != 0, (0..<24).contains(a.hour), (0..<60).contains(a.minute) else { return nil }
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: now),
                  let candidate = calendar.date(bySettingHour: a.hour, minute: a.minute, second: 0, of: day),
                  candidate > now else { continue }
            if a.fires(onWeekday: calendar.component(.weekday, from: candidate)) { return candidate }
        }
        return nil
    }

    /// Stable key for one occurrence, so a repeated check never re-delivers it.
    static func occurrenceKey(_ a: CustomAlarm, at fire: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        return String(format: "custom-%@-%04d%02d%02d-%02d%02d", a.id.uuidString,
                      c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0)
    }

    /// The .alarm entries that should occupy the band's slots right now: the
    /// ones whose next fire is soonest, up to `capacity`. When there are more
    /// .alarm entries than slots this rotates them as time passes; with capacity
    /// or fewer it simply returns them all.
    static func desiredNativeAlarms(_ entries: [CustomAlarm], now: Date, capacity: Int, calendar: Calendar = .current) -> [CustomAlarm] {
        guard capacity > 0 else { return [] }
        let ranked = entries.filter { $0.kind == .alarm }
            .compactMap { a -> (CustomAlarm, Date)? in nextFire(a, after: now, calendar: calendar).map { (a, $0) } }
            .sorted { $0.1 == $1.1 ? $0.0.id.uuidString < $1.0.id.uuidString : $0.1 < $1.1 }
        return Array(ranked.prefix(capacity).map { $0.0 })
    }

    /// Nudges whose trigger time (`fire - lead`) elapsed in (since, now], excluding ones whose
    /// occurrence key is already delivered. Each carries a \`stale\` flag: the
    /// caller journals every one but buzzes only the fresh ones. Oldest first.
    static func dueNudges(_ entries: [CustomAlarm], since: Date, now: Date,
                          delivered: Set<String>, maxLateness: TimeInterval = MAX_NUDGE_LATENESS,
                          lead: TimeInterval = NUDGE_LEAD, calendar: Calendar = .current) -> [DueNudge] {
        guard now > since else { return [] }
        var due: [DueNudge] = []
        for a in entries where a.kind == .nudge && a.enabled {
            // Walk each day touched by the window and test that day's fire time.
            var cursor = calendar.startOfDay(for: since)
            // `+ lead` so a fire just after midnight is found from the evening before.
            while cursor <= now.addingTimeInterval(lead) {
                if a.fires(onWeekday: calendar.component(.weekday, from: cursor)),
                   let fire = calendar.date(bySettingHour: a.hour, minute: a.minute, second: 0, of: cursor),
                   fire.addingTimeInterval(-lead) > since, fire.addingTimeInterval(-lead) <= now {
                    let key = occurrenceKey(a, at: fire, calendar: calendar)
                    if !delivered.contains(key) {
                        due.append(DueNudge(entry: a, key: key, fire: fire, stale: now.timeIntervalSince(fire) > maxLateness))
                    }
                }
                guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
                cursor = next
            }
        }
        return due.sorted { $0.fire < $1.fire }
    }
}
// MARK: - Band slot reconciliation

struct SlotKey: Hashable, Codable { let hour: Int; let minute: Int; let days: UInt8 }

/// One nudge occurrence found due. \`stale\` means older than the lateness budget:
/// journal it so it never repeats, but don't buzz.
struct DueNudge: Equatable {
    let entry: CustomAlarm
    let key: String
    let fire: Date
    let stale: Bool
}
extension CustomAlarm { var slot: SlotKey { SlotKey(hour: hour, minute: minute, days: days) } }

/// A delivered nudge, journaled before the buzz so a repeated check or relaunch
/// never buzzes twice for the same occurrence. Pruned after a couple of days.
struct NudgeReceipt: Codable, Identifiable, Equatable {
    var id = UUID()
    let key: String
    let date: Date
}

extension CustomAlarmEngine {
    /// Diff the desired native alarms against what's physically on the band.
    /// - current: every alarm slot currently on the band.
    /// - owned: slots the app may remove — the slots of all custom .alarm
    ///   entries. Anything not owned is the user's own alarm and is left alone.
    static func reconcile(desired: [CustomAlarm], current: [SlotKey], owned: Set<SlotKey>)
        -> (create: [CustomAlarm], delete: [SlotKey]) {
        let desiredSlots = Set(desired.map(\.slot))
        let present = Set(current)
        let delete = current.filter { owned.contains($0) && !desiredSlots.contains($0) }
        var seen = Set<SlotKey>()
        let create = desired.filter { !present.contains($0.slot) && seen.insert($0.slot).inserted }
        return (create, delete)
    }
}
