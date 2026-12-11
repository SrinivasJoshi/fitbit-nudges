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
    var isToday: Bool { date == Food.today() }
    /// The previous day is still on screen while the new date loads.
    var stale: Bool { day != nil && day?.date != date }

    /// Opens on today's cached numbers, if any, so launch never starts on a spinner.
    init() {
        if let saved = Self.readCache(), saved.date == date { day = saved; fromDisk = true }
    }

    func load() async {
        let requested = date
        loading = true; defer { loading = false }
        do {
            let fresh = try await FoodAPI.day(requested)
            guard requested == date else { return }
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

    func delete(_ entry: LogEntry) async {
        do { try await FoodAPI.deleteEntry(entry.id); await load() } catch { handle(error) }
    }

    private static func readCache() -> DayLog? {
        (try? Data(contentsOf: cacheFile)).flatMap { try? JSONDecoder().decode(DayLog.self, from: $0) }
    }

    private func handle(_ error: Error) { if let text = APIError.message(for: error) { self.error = text } }
}
