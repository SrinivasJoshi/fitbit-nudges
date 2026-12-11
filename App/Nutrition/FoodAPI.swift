import Foundation
import os
import Security

/// Thin client for the nutrition backend (docs/NUTRITION-API.md). One function
/// per route; errors are mapped once, in send.
enum FoodAPI {
    static let base: URL = {
        #if AIR_DIAGNOSTICS
        // Simulator testing against `wrangler dev`: --food-api http://127.0.0.1:8787
        let arguments = ProcessInfo.processInfo.arguments
        if let i = arguments.firstIndex(of: "--food-api"), arguments.count > i + 1, let url = URL(string: arguments[i + 1]) { return url }
        #endif
        return URL(string: "https://fitbit-nudges-backend.srinivasjoshi66.workers.dev")!
    }()

    static func login(password: String) async throws -> String {
        struct Body: Encodable { let password: String; let deviceLabel: String }
        struct Reply: Decodable { let token: String }
        let reply: Reply = try await send("POST", "auth/login", body: Body(password: password, deviceLabel: "iPhone"), auth: false)
        return reply.token
    }

    static func day(_ date: String) async throws -> DayLog { try await send("GET", "days/\(date)") }

    static func deleteEntry(_ id: String) async throws {
        let _: Ignored = try await send("DELETE", "log/entries/\(id)")
    }

    static func logout() async throws { let _: Ignored = try await send("POST", "auth/logout") }

    // Targets
    /// nil when no target is set (the server answers {"ok":true}).
    static func target(on date: String = Food.today()) async throws -> FoodTarget? {
        struct Reply: Decodable {
            let target: FoodTarget?
            init(from decoder: Decoder) throws { target = try? FoodTarget(from: decoder) }
        }
        let reply: Reply = try await send("GET", "targets", query: ["date": date])
        return reply.target
    }
    /// effectiveFrom defaults to today on the server when empty.
    static func setTarget(_ target: FoodTarget) async throws -> FoodTarget { try await send("PUT", "targets", body: target) }

    // Ingredients
    static func ingredients(matching q: String = "") async throws -> [Ingredient] {
        try await send("GET", "ingredients", query: q.isEmpty ? [:] : ["q": q])
    }
    static func createIngredient(_ input: IngredientInput) async throws -> Ingredient { try await send("POST", "ingredients", body: input) }
    static func updateIngredient(_ id: String, _ input: IngredientInput) async throws -> Ingredient {
        try await send("PATCH", "ingredients/\(id)", body: input)
    }
    static func archiveIngredient(_ id: String) async throws -> Ingredient { try await send("DELETE", "ingredients/\(id)") }
    static func makeDefault(_ id: String) async throws -> Ingredient { try await send("POST", "ingredients/\(id)/make-default") }

    // Meals
    static func meals(matching q: String = "") async throws -> [Meal] { try await send("GET", "meals", query: q.isEmpty ? [:] : ["q": q]) }
    static func meal(_ id: String) async throws -> MealDetail { try await send("GET", "meals/\(id)") }
    /// Every meal's detail at once (one request per meal, in parallel). Missing ones are skipped.
    static func mealDetails(_ meals: [Meal]) async -> [String: MealDetail] {
        await withTaskGroup(of: MealDetail?.self) { group in
            for meal in meals { group.addTask { try? await FoodAPI.meal(meal.id) } }
            var details: [String: MealDetail] = [:]
            for await detail in group { if let detail { details[detail.id] = detail } }
            return details
        }
    }
    static func archiveMeal(_ id: String) async throws -> Meal { try await send("DELETE", "meals/\(id)") }
    static func createMeal(_ input: MealInput) async throws -> MealDetail { try await send("POST", "meals", body: input) }
    static func updateMeal(_ id: String, _ input: MealInput) async throws -> MealDetail { try await send("PUT", "meals/\(id)", body: input) }

    // Log
    static func logMeal(date: String, category: FoodCategory, mealId: String, portion: FoodPortion) async throws -> LogEntry {
        struct Body: Encodable { let date: String; let category: FoodCategory; let mealId: String; let portion: FoodPortion }
        return try await send("POST", "log/entries", body: Body(date: date, category: category, mealId: mealId, portion: portion))
    }
    /// name nil = the server joins the ingredient names.
    static func logItems(date: String, category: FoodCategory, items: [GramsItem], name: String?) async throws -> LogEntry {
        struct Body: Encodable { let date: String; let category: FoodCategory; let items: [GramsItem]; let name: String? }
        return try await send("POST", "log/entries", body: Body(date: date, category: category, items: items, name: name))
    }
    static func updateEntry(_ id: String, _ change: EntryChange) async throws -> LogEntry {
        try await send("PATCH", "log/entries/\(id)", body: change)
    }

    // Label scans: a JPEG already resized to ≤ 2048 px and ≤ 4 MiB.
    static func scanLabel(jpeg: Data) async throws -> LabelScan {
        try await send("POST", "label-scans", raw: (jpeg, "image/jpeg"), timeout: 60)
    }

    // Voice: slow (3–25 s), so long timeouts. Nothing is logged until confirm.
    /// 16-bit PCM, 16 kHz, mono WAV.
    static func parseVoice(wav: Data, date: String) async throws -> VoiceDraft {
        try await send("POST", "voice/parse", query: ["date": date], raw: (wav, "audio/wav"), timeout: 90)
    }
    static func parseVoice(transcript: String, date: String) async throws -> VoiceDraft {
        struct Body: Encodable { let transcript: String; let date: String }
        return try await send("POST", "voice/parse", body: Body(transcript: transcript, date: date), timeout: 90)
    }
    /// A spoken recipe → ingredients with grams, for the meal builder. Saves nothing.
    static func parseMeal(wav: Data) async throws -> MealVoiceResult {
        try await send("POST", "voice/meal", raw: (wav, "audio/wav"), timeout: 90)
    }
    static func parseMeal(transcript: String) async throws -> MealVoiceResult {
        try await send("POST", "voice/meal", body: ["transcript": transcript], timeout: 90)
    }
    static func replyVoice(_ draftId: String, answer: String) async throws -> VoiceDraft {
        try await send("POST", "voice/drafts/\(draftId)/reply", body: ["answer": answer], timeout: 90)
    }
    static func confirmVoice(_ draftId: String) async throws -> VoiceConfirmation {
        try await send("POST", "voice/drafts/\(draftId)/confirm", timeout: 60)
    }

    #if AIR_DIAGNOSTICS
    /// Simulator testing without taps: --food-open <screen> (see FoodDayScreen and the Library).
    static let debugOpen: String? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let i = arguments.firstIndex(of: "--food-open"), arguments.count > i + 1 else { return nil }
        return arguments[i + 1]
    }()
    #else
    static let debugOpen: String? = nil
    #endif

    private struct Ignored: Decodable {}

    /// Every request with its status and time. On the Mac: Console.app → this iPhone → search "food-api".
    private static let log = Logger(subsystem: "com.medpar.air.companion", category: "food-api")

    private static func send<T: Decodable>(_ method: String, _ path: String, query: [String: String] = [:], body: Encodable? = nil,
                                           raw: (data: Data, type: String)? = nil, auth: Bool = true, timeout: TimeInterval = 20) async throws -> T {
        var url = base.appendingPathComponent(path)
        if !query.isEmpty { url.append(queryItems: query.map { URLQueryItem(name: $0.key, value: $0.value) }) }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        if let raw {
            request.setValue(raw.type, forHTTPHeaderField: "Content-Type")
            request.httpBody = raw.data
        }
        if auth {
            guard let token = FoodToken.load() else { throw APIError.unauthorized("not logged in") }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let started = ContinuousClock.now
        var status = 0   // 0: no answer (offline, timeout)
        defer {
            let ms = Int(started.duration(to: .now) / .milliseconds(1))
            log.notice("\(method, privacy: .public) \(path, privacy: .public) → \(status) in \(ms) ms")
        }
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) }
        catch let error as URLError where error.code == .cancelled { throw CancellationError() }
        catch let error as URLError where [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed].contains(error.code) { throw APIError.offline }
        catch let error as URLError { throw APIError.failed(status: 0, message: error.code == .timedOut ? "The server didn’t answer." : error.localizedDescription) }
        status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if let error = APIError.from(status: status, body: data) {
            // Any 401 on a signed-in call means the token was revoked: back to login, from any screen.
            if auth, case .unauthorized = error { await FoodSession.shared.expired() }
            throw error
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

/// The session token, in the Keychain like the device keys.
enum FoodToken {
    private static let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                              kSecAttrService as String: "com.medpar.air.companion.food-token",
                                              kSecAttrAccount as String: "air"]
    static func load() -> String? {
        #if AIR_DIAGNOSTICS
        // Simulator testing (unsigned builds have no Keychain): --food-token <token from a local login>.
        let arguments = ProcessInfo.processInfo.arguments
        if let i = arguments.firstIndex(of: "--food-token"), arguments.count > i + 1 { return arguments[i + 1] }
        #endif
        var query = base; query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func save(_ token: String) {
        delete()
        var add = base
        add[kSecValueData as String] = Data(token.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
    static func delete() { SecItemDelete(base as CFDictionary) }
}
