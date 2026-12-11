import Foundation
import Observation

/// Signed in or not. FoodAPI calls expired() on any 401, which shows login.
@MainActor @Observable final class FoodSession {
    static let shared = FoodSession()
    private init() {}
    private(set) var signedIn = FoodToken.load() != nil

    func signIn(password: String) async throws {
        FoodToken.save(try await FoodAPI.login(password: password))
        signedIn = true
    }
    func expired() { FoodToken.delete(); signedIn = false }
}

/// The day shown on Today: one GET /days/:date per load.
@MainActor @Observable final class DayState {
    var date = Food.today()
    private(set) var day: DayLog?
    private(set) var loading = false
    /// True while the day shown came from the on-disk cache (last load failed).
    private(set) var cached = false
    /// The last day loaded, kept across launches for offline use.
    private static let cacheFile = URL.cachesDirectory.appending(path: "food-day.json")
    /// Set when day was read from disk at launch; a failed first load then shows the offline banner.
    private var fromDisk = false
    var error: String?
    /// Saves still on their way to the server. Loads don't replace the day meanwhile (it would drop the change).
    private var saving = 0
    /// Only the newest load may set the day, so an older, slower answer never overwrites it.
    private var generation = 0
    var isToday: Bool { date == Food.today() }
    /// The previous day is still on screen while the new date loads.
    var stale: Bool { day != nil && day?.date != date }

    /// Opens on today's cached numbers, if any, so launch never starts on a spinner.
    init() {
        if let saved = Self.readCache(), saved.date == date { day = saved; fromDisk = true }
    }

    func load() async {
        let requested = date
        generation += 1
        let mine = generation
        loading = true; defer { loading = false }
        do {
            let fresh = try await FoodAPI.day(requested)
            guard requested == date, mine == generation, saving == 0 else { return }
            day = fresh; error = nil; cached = false; fromDisk = false
            if requested == Food.today() { try? JSONEncoder().encode(fresh).write(to: Self.cacheFile) }   // offline launches open on today
        } catch {
            guard requested == date else { handle(error); return }
            if day?.date != requested { day = nil }   // don't show the previous day under this date's header
            if fromDisk { cached = true }
            else if day == nil || cached, let saved = Self.readCache(), saved.date == requested { day = saved; cached = true }
            handle(error)
        }
    }

    func show(_ newDate: String) {
        guard newDate != date else { return }
        date = min(newDate, Food.today())
        if day?.date != date { cached = false; fromDisk = false }
        error = nil
    }

    /// Optimistic save: shows the change at once, saves in the background, then reloads the server's day.
    /// If the save fails, that reload undoes the change and the error says why.
    func apply(_ change: (inout DayLog) -> Void, save: @escaping () async throws -> Void) {
        if var shown = day { change(&shown); day = shown }
        saving += 1
        Task {
            var failure: String?
            do { try await save() } catch { failure = APIError.message(for: error).map { "Not saved. \($0)" } }
            saving -= 1
            if saving == 0 { await load() }
            if let failure { error = failure }   // after the reload, which clears errors
        }
    }

    func delete(_ entry: LogEntry) {
        apply({ $0.remove(entry.id) }) { try await FoodAPI.deleteEntry(entry.id) }
    }

    private static func readCache() -> DayLog? {
        (try? Data(contentsOf: cacheFile)).flatMap { try? JSONDecoder().decode(DayLog.self, from: $0) }
    }

    private func handle(_ error: Error) { if let text = APIError.message(for: error) { self.error = text } }
}
