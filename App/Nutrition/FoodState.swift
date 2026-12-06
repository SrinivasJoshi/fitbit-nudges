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
    var error: String?
    var isToday: Bool { date == Food.today() }

    func load() async {
        let requested = date
        loading = true; defer { loading = false }
        do {
            let fresh = try await FoodAPI.day(requested)
            guard requested == date else { return }
            day = fresh; error = nil; cached = false
            if requested == Food.today() { try? JSONEncoder().encode(fresh).write(to: Self.cacheFile) }   // offline launches open on today
        } catch {
            if requested == date, day == nil || cached, let data = try? Data(contentsOf: Self.cacheFile),
               let saved = try? JSONDecoder().decode(DayLog.self, from: data), saved.date == requested { day = saved; cached = true }
            handle(error)
        }
    }

    func show(_ newDate: String) {
        guard newDate != date else { return }
        date = min(newDate, Food.today())
        if day?.date != date { day = nil; cached = false }
        error = nil
    }

    func delete(_ entry: LogEntry) async {
        do { try await FoodAPI.deleteEntry(entry.id); await load() } catch { handle(error) }
    }

    private func handle(_ error: Error) { if let text = APIError.message(for: error) { self.error = text } }
}
