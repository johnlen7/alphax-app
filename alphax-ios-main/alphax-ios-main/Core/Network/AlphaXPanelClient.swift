// AlphaX — HTTP client for the AlphaX activation panel (painel-alphax).
//
// This is separate from `APIClient.swift` (which talks to Xtream-style media
// servers). It only handles the device-pairing handshake and the periodic
// entitlement check against the admin panel hosted by the AlphaX operator.

import Foundation

struct PairPollResponse: Decodable {
    let status: String                     // "pending" | "claimed" | "expired"
    let token: String?
    let features: PanelFeatures?
    let preset: PanelPreset?
    let userDisplayName: String?
    let expiresAt: String?
}

struct EntitlementResponse: Decodable {
    let status: String                     // "active" | "suspended" | "expired"
    let features: PanelFeatures?
    let preset: PanelPreset?
    let userDisplayName: String?
    let expiresAt: String?
}

enum AlphaXPanelError: Error, LocalizedError {
    case notConfigured
    case invalidResponse
    case server(Int, String?)
    case decoding(String)
    case transport(Error)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return String(localized: "panel.error_not_configured")
        case .invalidResponse:
            return String(localized: "panel.error_invalid_response")
        case .server(let code, let message):
            return message ?? String(format: String(localized: "panel.error_server_format"), code)
        case .decoding(let detail):
            return String(format: String(localized: "panel.error_decoding_format"), detail)
        case .transport(let error):
            return error.localizedDescription
        }
    }
}

@MainActor
final class AlphaXPanelClient {
    static let shared = AlphaXPanelClient()

    /// Base URL of the panel installation, e.g. `https://painel.alphax.com.br`.
    /// The path `/api/alphax/...` is appended automatically.
    private(set) var baseURL: URL?

    /// Override or set programmatically. Falls back to a compiled-in default
    /// from `Configuration.plist` (key `AlphaXPanelBaseURL`) if present, else
    /// stays nil and pairing will surface a configuration error.
    func configure(baseURL: URL) {
        self.baseURL = baseURL
    }

    private init() {
        if let configured = Self.compiledBaseURL() {
            self.baseURL = configured
        }
    }

    private static func compiledBaseURL() -> URL? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "AlphaXPanelBaseURL") as? String,
              !raw.isEmpty,
              let url = URL(string: raw) else {
            return nil
        }
        return url
    }

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    // MARK: - Endpoints

    /// Tells the panel "this device wants to be paired". The MAC + activation
    /// key together identify a pending pairing — both must match for the
    /// public `activate.php` page to claim it. Idempotent: re-calling refreshes
    /// the TTL and updates the stored key.
    func pairInit(mac: String, key: String) async throws {
        struct Body: Encodable {
            let mac_address: String
            let device_key: String
        }
        try await postVoid(
            path: "/api/alphax/pair-init.php",
            body: Body(mac_address: mac, device_key: key)
        )
    }

    /// iOS calls this every few seconds while the SignInView is open.
    /// Returns `pending` until the admin claims, then returns the bearer
    /// token + feature flags.
    func pairPoll(mac: String) async throws -> PairPollResponse {
        try await get(
            path: "/api/alphax/pair-poll.php",
            query: ["mac_address": mac],
            as: PairPollResponse.self
        )
    }

    /// Re-validates an existing paired token. Called periodically and on app
    /// launch — the admin may have suspended the user, changed features, or
    /// updated preset credentials.
    func entitlement(token: String, mac: String) async throws -> EntitlementResponse {
        try await get(
            path: "/api/alphax/entitlement.php",
            query: ["mac_address": mac],
            bearer: token,
            as: EntitlementResponse.self
        )
    }

    // MARK: - HTTP plumbing

    private func get<T: Decodable>(
        path: String,
        query: [String: String] = [:],
        bearer: String? = nil,
        as type: T.Type
    ) async throws -> T {
        guard let url = makeURL(path: path, query: query) else {
            throw AlphaXPanelError.notConfigured
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        if let bearer { request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await execute(request, as: T.self)
    }

    private func postVoid<B: Encodable>(path: String, body: B) async throws {
        guard let url = makeURL(path: path) else { throw AlphaXPanelError.notConfigured }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(body)
        _ = try await execute(request, as: EmptyDecodable.self, allowEmpty: true)
    }

    private struct EmptyDecodable: Decodable {}

    private func execute<T: Decodable>(
        _ request: URLRequest,
        as type: T.Type,
        allowEmpty: Bool = false
    ) async throws -> T {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw AlphaXPanelError.transport(error)
        }
        guard let http = response as? HTTPURLResponse else {
            throw AlphaXPanelError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8)
            throw AlphaXPanelError.server(http.statusCode, message)
        }
        if allowEmpty, data.isEmpty {
            // Caller will discard. Return a freshly decoded empty object.
            // EmptyDecodable has no required fields so this works.
            return try JSONDecoder().decode(T.self, from: Data("{}".utf8))
        }
        do {
            let decoder = JSONDecoder()
            return try decoder.decode(T.self, from: data)
        } catch {
            throw AlphaXPanelError.decoding(error.localizedDescription)
        }
    }

    private func makeURL(path: String, query: [String: String] = [:]) -> URL? {
        guard let base = baseURL else { return nil }
        var components = URLComponents(url: base, resolvingAgainstBaseURL: false)
        let basePath = components?.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? ""
        let combined = basePath.isEmpty ? path : "/\(basePath)\(path)"
        components?.path = combined
        if !query.isEmpty {
            components?.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        return components?.url
    }
}
