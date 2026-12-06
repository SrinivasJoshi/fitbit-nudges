import Foundation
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
    static func archiveMeal(_ id: String) async throws -> Meal { try await send("DELETE", "meals/\(id)") }

    // Log
    static func logMeal(date: String, category: FoodCategory, mealId: String, portion: FoodPortion) async throws -> LogEntry {
        struct Body: Encodable { let date: String; let category: FoodCategory; let mealId: String; let portion: FoodPortion }
        return try await send("POST", "log/entries", body: Body(date: date, category: category, mealId: mealId, portion: portion))
    }
    static func updateEntry(_ id: String, _ change: EntryChange) async throws -> LogEntry {
        try await send("PATCH", "log/entries/\(id)", body: change)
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

    private static func send<T: Decodable>(_ method: String, _ path: String, query: [String: String] = [:], body: Encodable? = nil,
                                           auth: Bool = true, timeout: TimeInterval = 20) async throws -> T {
        var url = base.appendingPathComponent(path)
        if !query.isEmpty { url.append(queryItems: query.map { URLQueryItem(name: $0.key, value: $0.value) }) }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        if auth {
            guard let token = FoodToken.load() else { throw APIError.unauthorized("not logged in") }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) }
        catch let error as URLError where error.code == .cancelled { throw CancellationError() }
        catch let error as URLError where [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed].contains(error.code) { throw APIError.offline }
        catch let error as URLError { throw APIError.failed(status: 0, message: error.code == .timedOut ? "The server didn’t answer." : error.localizedDescription) }
        if let error = APIError.from(status: (response as? HTTPURLResponse)?.statusCode ?? 0, body: data) {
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
