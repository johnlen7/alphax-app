// AlphaX — API Client for media server
// Catalog (live, VOD, series) is fetched directly from the user-configured
// media server using the standard player_api.php protocol. When no server is
// configured (`isDemoMode == true`), catalog methods return DemoCatalog data
// so the app is browsable without an account.

import Foundation
import OSLog

final class APIClient {
    static let shared = APIClient()
    
    private init() {}

    private lazy var apiSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 6
        config.waitsForConnectivity = false
        config.httpShouldSetCookies = false
        config.timeoutIntervalForResource = 60
        return URLSession(configuration: config)
    }()
    
    private let sessionLock = NSLock()
    private var _baseURL: String = ""
    private var _username: String = ""
    private var _password: String = ""

    private struct SessionSnapshot {
        let baseURL: String
        let username: String
        let password: String
        let fingerprint: String
    }

    /// Base URL including path to player_api.php (e.g. https://example.com/player_api.php)
    var baseURL: String { sessionSnapshot().baseURL }
    var username: String { sessionSnapshot().username }
    var password: String { sessionSnapshot().password }
    var sessionFingerprint: String { sessionSnapshot().fingerprint }

    /// True when no media server is configured. Catalog endpoints return demo
    /// data in this state, so the app remains fully usable before login.
    var isDemoMode: Bool { sessionSnapshot().baseURL.isEmpty }
    
    /// Stream base = baseURL with /player_api.php removed (for live/movie/series URLs)
    var streamBase: String {
        Self.streamBase(from: sessionSnapshot().baseURL)
    }

    var streamCredentials: (username: String, password: String)? {
        let session = sessionSnapshot()
        guard !session.username.isEmpty, !session.password.isEmpty else { return nil }
        return (session.username, session.password)
    }

    func configureSession(baseURL: String, username: String, password: String) {
        let normalizedBaseURL = normalizedPlayerAPIURL(from: baseURL)
        sessionLock.withLock {
            _baseURL = normalizedBaseURL
            _username = username
            _password = password
        }
        AppLogger.auth.info("APIClient session configured - baseURL: \(normalizedBaseURL, privacy: .public)")
    }

    func clearSession() {
        AppLogger.auth.info("APIClient session cleared")
        let previousFingerprint = sessionSnapshot().fingerprint
        StreamFormatCache.clear(sessionFingerprint: previousFingerprint)
        sessionLock.withLock {
            _baseURL = ""
            _username = ""
            _password = ""
        }
    }
    
    // MARK: - Auth
    /// Fetch server user_info (requires baseURL/username/password already set)
    func fetchUserInfo() async throws -> UserInfo? {
        let session = sessionSnapshot()
        guard !session.baseURL.isEmpty else { return nil }
        guard var components = URLComponents(string: session.baseURL) else { throw APIError.invalidURL }
        components.queryItems = [
            URLQueryItem(name: "username", value: session.username),
            URLQueryItem(name: "password", value: session.password)
        ]
        let (data, http, _) = try await requestDataHandlingATS(
            from: components,
            persistFromHTTPBaseURL: session.baseURL
        )
        if (200...299).contains(http.statusCode) == false {
            throw APIError.authFailed("HTTP \(http.statusCode)")
        }
        guard isJSONResponse(http, data: data) else {
            throw APIError.invalidContentType(http.value(forHTTPHeaderField: "Content-Type"))
        }
        let decoded = try? JSONDecoder().decode(ServerAuthResponse.self, from: data)
        return decoded?.userInfo
    }
    
    /// Legacy: authenticate directly against server URL (used when not using AlphaX API)
    func authenticate(username: String, password: String, baseURL: String) async throws -> ServerAuthResponse {
        let normalizedURL = normalizedPlayerAPIURL(from: baseURL)
        guard var components = URLComponents(string: normalizedURL) else {
            throw APIError.invalidURL
        }
        components.queryItems = [
            URLQueryItem(name: "username", value: username),
            URLQueryItem(name: "password", value: password)
        ]
        let (data, http, requestURL) = try await requestDataHandlingATS(
            from: components,
            timeoutInterval: requestTimeout(forAction: nil, extra: [])
        )
        if (200...299).contains(http.statusCode) == false {
            throw APIError.authFailed("HTTP \(http.statusCode)")
        }
        guard isJSONResponse(http, data: data) else {
            throw APIError.invalidContentType(http.value(forHTTPHeaderField: "Content-Type"))
        }
        let decoded = try JSONDecoder().decode(ServerAuthResponse.self, from: data)
        if decoded.userInfo?.auth != 1 {
            throw APIError.authFailed(decoded.userInfo?.message ?? "Invalid credentials")
        }
        let effectiveBaseURL = updatedBaseURLSchemeIfNeeded(
            sourceBaseURL: normalizedURL,
            targetScheme: requestURL.scheme
        ) ?? normalizedURL
        configureSession(baseURL: effectiveBaseURL, username: username, password: password)
        return decoded
    }
    
    // MARK: - Categories
    func getLiveCategories() async throws -> [LiveCategory] {
        if isDemoMode { return DemoCatalog.liveCategories() }
        return try await getLossyArray(action: "get_live_categories", as: LiveCategory.self)
    }

    func getVodCategories() async throws -> [VodCategory] {
        if isDemoMode { return DemoCatalog.vodCategories() }
        return try await getLossyArray(action: "get_vod_categories", as: VodCategory.self)
    }

    func getSeriesCategories() async throws -> [SeriesCategory] {
        if isDemoMode { return DemoCatalog.seriesCategories() }
        return try await getLossyArray(action: "get_series_categories", as: SeriesCategory.self)
    }

    // MARK: - Streams
    func getLiveStreams(categoryId: String? = nil) async throws -> [LiveStream] {
        if isDemoMode { return DemoCatalog.liveStreams(categoryId: categoryId) }
        return try await getLossyArray(
            action: "get_live_streams",
            extra: categoryId.map { [("category_id", $0)] } ?? [],
            as: LiveStream.self
        )
    }

    func getVodStreams(categoryId: String? = nil) async throws -> [VodStream] {
        if isDemoMode { return DemoCatalog.vodStreams(categoryId: categoryId) }
        return try await getLossyArray(
            action: "get_vod_streams",
            extra: categoryId.map { [("category_id", $0)] } ?? [],
            as: VodStream.self
        )
    }

    func getSeries(categoryId: String? = nil) async throws -> [SeriesInfo] {
        if isDemoMode { return DemoCatalog.seriesList(categoryId: categoryId) }
        return try await getLossyArray(
            action: "get_series",
            extra: categoryId.map { [("category_id", $0)] } ?? [],
            as: SeriesInfo.self
        )
    }

    // MARK: - Search
    func searchLiveStreams(query: String) async throws -> [LiveStream] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        if isDemoMode {
            return DemoCatalog.liveStreams(categoryId: nil)
                .filter { $0.name.localizedCaseInsensitiveContains(q) }
        }
        return try await getLossyArray(action: "get_live_streams", extra: [("search", q)], as: LiveStream.self)
    }

    func searchVodStreams(query: String) async throws -> [VodStream] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        if isDemoMode {
            return DemoCatalog.vodStreams(categoryId: nil)
                .filter { $0.name.localizedCaseInsensitiveContains(q) }
        }
        return try await getLossyArray(action: "get_vod_streams", extra: [("search", q)], as: VodStream.self)
    }

    func searchSeries(query: String) async throws -> [SeriesInfo] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        if isDemoMode {
            return DemoCatalog.seriesList(categoryId: nil)
                .filter { $0.name.localizedCaseInsensitiveContains(q) }
        }
        return try await getLossyArray(action: "get_series", extra: [("search", q)], as: SeriesInfo.self)
    }

    func getShortEpg(streamId: Int, limit: Int = 50) async throws -> [EpgProgramme] {
        if isDemoMode { return DemoCatalog.shortEpg(streamId: streamId, limit: limit) }
        return try await getLossyArray(
            action: "get_short_epg",
            extra: [("stream_id", "\(streamId)"), ("limit", "\(limit)")],
            as: EpgProgramme.self
        )
    }

    func getSeriesInfo(seriesId: String) async throws -> SeriesInfoResponse {
        if isDemoMode { throw APIError.notAuthenticated }
        return try await get(action: "get_series_info", extra: [("series_id", seriesId)], as: SeriesInfoResponse.self)
    }

    /// Get detailed VOD info (synopsis, cast, director, genre, etc.)
    func getVodInfo(vodId: Int) async throws -> VodInfoResponse {
        if isDemoMode { throw APIError.notAuthenticated }
        return try await get(action: "get_vod_info", extra: [("vod_id", "\(vodId)")], as: VodInfoResponse.self)
    }
    
    // MARK: - Generic GET
    private func get<T: Decodable>(action: String, extra: [(String, String)] = [], as type: T.Type) async throws -> T {
        let session = sessionSnapshot()
        guard session.baseURL.isEmpty == false else { throw APIError.notAuthenticated }
        guard var components = URLComponents(string: session.baseURL) else { throw APIError.invalidURL }
        var items: [URLQueryItem] = [
            URLQueryItem(name: "username", value: session.username),
            URLQueryItem(name: "password", value: session.password),
            URLQueryItem(name: "action", value: action)
        ]
        items += extra.map { URLQueryItem(name: $0.0, value: $0.1) }
        components.queryItems = items
        let (data, http, _) = try await requestDataHandlingATS(
            from: components,
            persistFromHTTPBaseURL: session.baseURL,
            timeoutInterval: requestTimeout(forAction: action, extra: extra)
        )
        if (200...299).contains(http.statusCode) == false {
            throw APIError.authFailed("HTTP \(http.statusCode)")
        }
        guard isJSONResponse(http, data: data) else {
            throw APIError.invalidContentType(http.value(forHTTPHeaderField: "Content-Type"))
        }
        do {
            return try await decodeJSON(T.self, from: data)
        } catch {
            if let str = String(data: data, encoding: .utf8), !str.isEmpty, !str.hasPrefix("{"), !str.hasPrefix("[") {
                throw APIError.authFailed("Invalid response")
            }
            throw error
        }
    }
    private func getLossyArray<T: Decodable>(
        action: String,
        extra: [(String, String)] = [],
        as type: T.Type
    ) async throws -> [T] {
        let session = sessionSnapshot()
        guard session.baseURL.isEmpty == false else {
            AppLogger.network.error("getLossyArray '\(action, privacy: .public)' - not authenticated (baseURL is empty)")
            throw APIError.notAuthenticated
        }
        guard var components = URLComponents(string: session.baseURL) else {
            AppLogger.network.error("getLossyArray '\(action, privacy: .public)' - invalid baseURL: \(session.baseURL, privacy: .public)")
            throw APIError.invalidURL
        }
        var items: [URLQueryItem] = [
            URLQueryItem(name: "username", value: session.username),
            URLQueryItem(name: "password", value: session.password),
            URLQueryItem(name: "action", value: action)
        ]
        items += extra.map { URLQueryItem(name: $0.0, value: $0.1) }
        components.queryItems = items
        AppLogger.network.debug("GET action=\(action, privacy: .public) extra=\(extra.map(\.0).joined(separator: ","), privacy: .public)")
        let (data, http, finalURL) = try await requestDataHandlingATS(
            from: components,
            persistFromHTTPBaseURL: session.baseURL,
            timeoutInterval: requestTimeout(forAction: action, extra: extra)
        )
        AppLogger.network.debug("HTTP \(http.statusCode) action=\(action, privacy: .public) bytes=\(data.count) url=\(finalURL.absoluteString, privacy: .public)")
        if (200...299).contains(http.statusCode) == false {
            AppLogger.network.error("action=\(action, privacy: .public) HTTP \(http.statusCode)")
            throw APIError.authFailed("HTTP \(http.statusCode)")
        }
        guard isJSONResponse(http, data: data) else {
            let ct = http.value(forHTTPHeaderField: "Content-Type") ?? "nil"
            AppLogger.network.error("action=\(action, privacy: .public) unexpected Content-Type: \(ct, privacy: .public) - first 200 bytes: \(String(data: data.prefix(200), encoding: .utf8) ?? "<binary>", privacy: .public)")
            throw APIError.invalidContentType(ct)
        }
        // Some servers return tiny non-decodable payloads (e.g. empty string value
        // instead of empty array for EPG). Treat very small responses as empty.
        if data.count < 24 {
            let preview = String(data: data, encoding: .utf8) ?? ""
            let trimmed = preview.trimmingCharacters(in: .whitespacesAndNewlines)
            let isEmpty = trimmed.isEmpty
                || trimmed == "[]"
                || trimmed == "{}"
                || trimmed == "null"
                || trimmed == "\"\""
                || trimmed == "false"
            if isEmpty || !trimmed.hasPrefix("[") {
                AppLogger.network.debug("action=\(action, privacy: .public) tiny/empty response (\(data.count) bytes) — returning empty array")
                return []
            }
        }
        if let decoded = try? await decodeJSON([T].self, from: data) {
            AppLogger.network.debug("action=\(action, privacy: .public) decoded as plain array - count=\(decoded.count)")
            return decoded
        }
        if let envelope = try? await decodeJSON(EnvelopeArray<T>.self, from: data), envelope.foundKey {
            AppLogger.network.debug("action=\(action, privacy: .public) decoded as envelope - count=\(envelope.items.count)")
            return envelope.items
        }
        if let dictionary = try? await decodeJSON(DictionaryValuesArray<T>.self, from: data), !dictionary.items.isEmpty {
            AppLogger.network.debug("action=\(action, privacy: .public) decoded as dict values - count=\(dictionary.items.count)")
            return dictionary.items
        }
        if let lossyDictionary = try? await decodeJSON(LossyDictionaryValues<T>.self, from: data), !lossyDictionary.items.isEmpty {
            AppLogger.network.debug("action=\(action, privacy: .public) decoded as lossy dict - count=\(lossyDictionary.items.count)")
            return lossyDictionary.items
        }
        let lossy = try await decodeJSON(LossyArray<T>.self, from: data)
        AppLogger.network.debug("action=\(action, privacy: .public) decoded as lossy array - count=\(lossy.items.count)")
        return lossy.items
    }
    private func requestDataHandlingATS(
        from components: URLComponents,
        persistFromHTTPBaseURL: String? = nil,
        timeoutInterval: TimeInterval = 20
    ) async throws -> (Data, HTTPURLResponse, URL) {
        guard let url = components.url else { throw APIError.invalidURL }
        do {
            let (data, http) = try await performDataRequest(url: url, timeoutInterval: timeoutInterval)
            return (data, http, url)
        } catch {
            let scheme = components.scheme?.lowercased()

            if scheme == "http",
               isATSSecureConnectionError(error) {
                AppLogger.network.info("ATS upgrade HTTP->HTTPS for \(url.host ?? url.absoluteString, privacy: .public)")
                var secureComponents = components
                secureComponents.scheme = "https"
                if let secureURL = secureComponents.url {
                    let (data, http) = try await performDataRequest(
                        url: secureURL,
                        timeoutInterval: timeoutInterval
                    )
                    if let persistFromHTTPBaseURL {
                        persistBaseURLSchemeIfNeeded(from: persistFromHTTPBaseURL, to: "https")
                    }
                    return (data, http, secureURL)
                }
            }

            if scheme == "https",
               isHTTPSDowngradeCandidate(error) {
                AppLogger.network.warning("HTTPS failed; trying HTTP fallback for \(url.host ?? url.absoluteString, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
                var insecureComponents = components
                insecureComponents.scheme = "http"
                if let insecureURL = insecureComponents.url {
                    let (data, http) = try await performDataRequest(
                        url: insecureURL,
                        timeoutInterval: timeoutInterval
                    )
                    if let persistFromHTTPBaseURL {
                        persistBaseURLSchemeIfNeeded(from: persistFromHTTPBaseURL, to: "http")
                    }
                    return (data, http, insecureURL)
                }
            }

            AppLogger.network.error("Request failed - url=\(url.absoluteString, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    private func performDataRequest(
        url: URL,
        timeoutInterval: TimeInterval
    ) async throws -> (Data, HTTPURLResponse) {
        let maxAttempts = 2
        var lastError: Error?

        for attempt in 1...maxAttempts {
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = timeoutInterval
                let (data, response) = try await apiSession.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw APIError.invalidURL }
                return (data, http)
            } catch {
                lastError = error
                guard attempt < maxAttempts, isTransientRequestError(error) else {
                    throw error
                }
                AppLogger.network.warning("Transient request error, retrying attempt \(attempt + 1)/\(maxAttempts) for \(url.absoluteString, privacy: .public) - \(error.localizedDescription, privacy: .public)")
                let baseDelay: UInt64 = 300_000_000 // 300ms
                let exponentialDelay = baseDelay * UInt64(1 << (attempt - 1))
                let jitter = UInt64.random(in: 0...(exponentialDelay / 4))
                try? await Task.sleep(nanoseconds: exponentialDelay + jitter)
            }
        }

        throw lastError ?? URLError(.unknown)
    }

    private func isATSSecureConnectionError(_ error: Error) -> Bool {
        if let urlError = error as? URLError {
            return urlError.code == .appTransportSecurityRequiresSecureConnection
        }
        let nsError = error as NSError
        return nsError.domain == NSURLErrorDomain &&
            nsError.code == -1022
    }

    private func isHTTPSDowngradeCandidate(_ error: Error) -> Bool {
        guard let urlError = error as? URLError else {
            let nsError = error as NSError
            if nsError.domain != NSURLErrorDomain { return false }
            return [-1200, -1201, -1202, -1203, -1204, -1205, -1206, -1001, -1004, -1003, -1005].contains(nsError.code)
        }

        switch urlError.code {
        case .secureConnectionFailed,
             .serverCertificateHasBadDate,
             .serverCertificateUntrusted,
             .serverCertificateHasUnknownRoot,
             .serverCertificateNotYetValid,
             .clientCertificateRejected,
             .clientCertificateRequired,
             .cannotConnectToHost,
             .cannotFindHost,
             .networkConnectionLost,
             .timedOut:
            return true
        default:
            return false
        }
    }

    private func isTransientRequestError(_ error: Error) -> Bool {
        guard let urlError = error as? URLError else { return false }
        switch urlError.code {
        case .timedOut,
             .networkConnectionLost,
             .cannotConnectToHost,
             .cannotFindHost,
             .dnsLookupFailed,
             .notConnectedToInternet:
            return true
        default:
            return false
        }
    }

    private func persistBaseURLSchemeIfNeeded(from sourceBaseURL: String, to targetScheme: String) {
        guard targetScheme == "http" || targetScheme == "https" else { return }
        guard let updatedBaseURL = updatedBaseURLSchemeIfNeeded(sourceBaseURL: sourceBaseURL, targetScheme: targetScheme) else {
            return
        }
        let didUpdateSession = sessionLock.withLock { () -> Bool in
            guard _baseURL == sourceBaseURL, _baseURL != updatedBaseURL else { return false }
            _baseURL = updatedBaseURL
            return true
        }
        guard didUpdateSession else { return }
        _ = KeychainHelper.save(updatedBaseURL, for: .baseURL)
        AppLogger.network.info("Persisted API baseURL scheme update -> \(updatedBaseURL, privacy: .public)")
    }

    private func updatedBaseURLSchemeIfNeeded(sourceBaseURL: String, targetScheme: String?) -> String? {
        guard let targetScheme, targetScheme == "http" || targetScheme == "https" else { return nil }
        guard var components = URLComponents(string: sourceBaseURL),
              let currentScheme = components.scheme?.lowercased(),
              currentScheme != targetScheme else {
            return nil
        }
        components.scheme = targetScheme
        return components.string
    }

    private func requestTimeout(forAction action: String?, extra: [(String, String)]) -> TimeInterval {
        guard let action else { return 20 }
        let queryMap = Dictionary(uniqueKeysWithValues: extra.map { ($0.0, $0.1) })
        let hasCategoryFilter = (queryMap["category_id"]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
        let hasSearchFilter = (queryMap["search"]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)

        switch action {
        case "get_vod_streams", "get_series", "get_live_streams":
            if !hasCategoryFilter && !hasSearchFilter {
                return 45
            }
            return 28
        case "get_vod_categories", "get_series_categories", "get_live_categories":
            return 18
        default:
            return 20
        }
    }

    private func sessionSnapshot() -> SessionSnapshot {
        sessionLock.withLock {
            SessionSnapshot(
                baseURL: _baseURL,
                username: _username,
                password: _password,
                fingerprint: Self.stableSessionFingerprint(baseURL: _baseURL, username: _username, password: _password)
            )
        }
    }
    private static func streamBase(from baseURL: String) -> String {
        var value = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasSuffix("/") { value.removeLast() }
        if value.hasSuffix("/player_api.php") {
            return String(value.dropLast("/player_api.php".count))
        }
        if value.hasSuffix("player_api.php") {
            return String(value.dropLast("player_api.php".count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
        return value
    }
    private static func stableSessionFingerprint(baseURL: String, username: String, password: String) -> String {
        let normalizedBaseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedPassword = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedBaseURL.isEmpty, !normalizedUsername.isEmpty, !normalizedPassword.isEmpty else {
            return "anonymous"
        }
        let seed = "\(normalizedBaseURL)|\(normalizedUsername)|\(normalizedPassword)"
        var hash: UInt64 = 1_469_598_103_934_665_603
        for byte in seed.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return String(hash, radix: 16)
    }
    private func normalizedPlayerAPIURL(from raw: String) -> String {
        var normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return "" }
        while normalized.hasSuffix("/") { normalized.removeLast() }
        if normalized.hasSuffix("/player_api.php") || normalized.hasSuffix("player_api.php") {
            return normalized
        }
        return "\(normalized)/player_api.php"
    }

    private func isJSONResponse(_ response: HTTPURLResponse, data: Data) -> Bool {
        let contentType = response.value(forHTTPHeaderField: "Content-Type")?.lowercased()
        if let contentType {
            if contentType.contains("application/json") ||
                contentType.contains("text/json") ||
                contentType.contains("application/problem+json") ||
                contentType.contains("application/ld+json") ||
                contentType.contains("application/javascript") ||
                contentType.contains("text/javascript") {
                return true
            }
        } else {
            // Some media servers omit Content-Type entirely.
            return isLikelyJSONPayload(data)
        }
        return isLikelyJSONPayload(data)
    }

    private func isLikelyJSONPayload(_ data: Data) -> Bool {
        guard let first = data.first(where: { byte in
            byte != 0x20 && byte != 0x09 && byte != 0x0A && byte != 0x0D
        }) else { return false }
        return first == 0x7B || first == 0x5B
    }

    private func decodeJSON<T: Decodable>(_ type: T.Type, from data: Data) async throws -> T {
        try await Task.detached(priority: .userInitiated) {
            try JSONDecoder().decode(T.self, from: data)
        }.value
    }
}

private struct LossyArray<T: Decodable>: Decodable {
    var items: [T] = []

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var decoded: [T] = []
        while !container.isAtEnd {
            if let value = try? container.decode(T.self) {
                decoded.append(value)
            } else {
                _ = try? container.decode(DiscardDecodable.self)
            }
        }
        items = decoded
    }
}

private struct DictionaryValuesArray<T: Decodable>: Decodable {
    var items: [T] = []

    init(from decoder: Decoder) throws {
        let dictionary = try [String: T](from: decoder)
        items = Array(dictionary.values)
    }
}

private struct LossyDictionaryValues<T: Decodable>: Decodable {
    var items: [T] = []

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        var decoded: [T] = []
        for key in container.allKeys {
            if let value = try? container.decode(T.self, forKey: key) {
                decoded.append(value)
            } else {
                _ = try? container.decode(DiscardDecodable.self, forKey: key)
            }
        }
        items = decoded
    }
}

private struct EnvelopeArray<T: Decodable>: Decodable {
    var items: [T] = []
    /// True when at least one candidate key was found in the response.
    var foundKey: Bool = false

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        let candidateKeys = ["data", "streams", "series", "channels", "categories", "results", "items", "epg_listings", "listings"]

        for candidate in candidateKeys {
            guard let key = DynamicCodingKey(stringValue: candidate), container.contains(key) else {
                continue
            }
            foundKey = true
            if let direct = try? container.decode([T].self, forKey: key) {
                items = direct
                return
            }
            if let lossyArray = try? container.decode(LossyArray<T>.self, forKey: key), !lossyArray.items.isEmpty {
                items = lossyArray.items
                return
            }
            if let dictValues = try? container.decode(DictionaryValuesArray<T>.self, forKey: key), !dictValues.items.isEmpty {
                items = dictValues.items
                return
            }
            if let lossyDict = try? container.decode(LossyDictionaryValues<T>.self, forKey: key), !lossyDict.items.isEmpty {
                items = lossyDict.items
                return
            }
        }
    }
}

private struct DynamicCodingKey: CodingKey {
    let stringValue: String
    let intValue: Int?

    init?(stringValue: String) {
        self.stringValue = stringValue
        self.intValue = Int(stringValue)
    }

    init?(intValue: Int) {
        self.stringValue = String(intValue)
        self.intValue = intValue
    }
}

private struct DiscardDecodable: Decodable {}

enum APIError: LocalizedError {
    case invalidURL
    case notAuthenticated
    case authFailed(String)
    case invalidContentType(String?)
    
    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid URL"
        case .notAuthenticated: return "Not authenticated"
        case .authFailed(let msg): return msg
        case .invalidContentType(let type):
            return "Invalid response content type: \(type ?? "unknown")"
        }
    }
}

private extension NSLock {
    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock()
        defer { unlock() }
        return try body()
    }
}

// MARK: - DemoCatalog (inlined; deterministic placeholder catalog used when
// no media server is configured — see APIClient.isDemoMode).

enum DemoCatalog {
    static let streamIdBase: Int = 900_000_000

    static func isDemoStreamId(_ id: Int) -> Bool {
        id >= streamIdBase
    }

    static func isDemoCategoryId(_ id: String) -> Bool {
        id.hasPrefix("demo-")
    }

    static func isDemoSeriesId(_ id: String?) -> Bool {
        guard let id else { return false }
        return id.hasPrefix("demo-s-")
    }

    static var demoPlot: String { String(localized: "demo.detail.plot") }
    static var demoCast: String { String(localized: "demo.detail.cast") }
    static var demoDirector: String { String(localized: "demo.detail.director") }
    static var demoGenre: String { String(localized: "demo.detail.genre") }
    static var demoLiveBadge: String { String(localized: "demo.player.live_badge") }

    static func liveCategories() -> [LiveCategory] {
        let format = String(localized: "demo.category.format")
        return (1...10).map { i in
            LiveCategory(
                categoryId: "demo-live-\(i)",
                categoryName: String(format: format, i)
            )
        }
    }

    static func liveStreams(categoryId: String? = nil) -> [LiveStream] {
        let categories = liveCategories()
        let selected: [LiveCategory]
        if let categoryId, !categoryId.isEmpty {
            selected = categories.filter { $0.categoryId == categoryId }
        } else {
            selected = categories
        }

        let channelFormat = String(localized: "demo.channel.format")
        var streams: [LiveStream] = []
        var runningStreamId = streamIdBase + 1

        for (catIndex, cat) in selected.enumerated() {
            let count = 5 + (catIndex * 3 + 2) % 8
            for channelIndex in 1...count {
                let globalNumber = (catIndex * 20) + channelIndex
                streams.append(
                    LiveStream(
                        num: globalNumber,
                        name: String(format: channelFormat, channelIndex),
                        streamType: "live",
                        streamId: runningStreamId,
                        streamIcon: nil,
                        epgChannelId: nil,
                        added: nil,
                        categoryIds: [cat.categoryId],
                        categoryName: cat.categoryName,
                        containerExtension: nil,
                        directSource: nil
                    )
                )
                runningStreamId += 1
            }
        }
        return streams
    }

    static func vodCategories() -> [VodCategory] {
        let keys: [String.LocalizationValue] = [
            "demo.vod.cat.action",
            "demo.vod.cat.comedy",
            "demo.vod.cat.drama",
            "demo.vod.cat.documentary",
            "demo.vod.cat.family",
            "demo.vod.cat.animation",
            "demo.vod.cat.scifi",
            "demo.vod.cat.classics"
        ]
        return keys.enumerated().map { (i, key) in
            VodCategory(
                categoryId: "demo-vod-\(i + 1)",
                categoryName: String(localized: key)
            )
        }
    }

    static func vodStreams(categoryId: String? = nil) -> [VodStream] {
        let categories = vodCategories()
        let selected: [VodCategory]
        if let categoryId, !categoryId.isEmpty {
            selected = categories.filter { $0.categoryId == categoryId }
        } else {
            selected = categories
        }

        let movieFormat = String(localized: "demo.movie.format")
        var streams: [VodStream] = []
        var runningStreamId = streamIdBase + 10_000

        for (catIndex, cat) in selected.enumerated() {
            let count = 6 + (catIndex * 5 + 3) % 10
            for movieIndex in 1...count {
                streams.append(
                    VodStream(
                        num: movieIndex,
                        name: String(format: movieFormat, movieIndex),
                        streamType: "movie",
                        streamId: runningStreamId,
                        streamIcon: nil,
                        rating: nil,
                        rating5based: nil,
                        added: nil,
                        categoryIds: [cat.categoryId],
                        containerExtension: nil,
                        customSid: nil,
                        directSource: nil
                    )
                )
                runningStreamId += 1
            }
        }
        return streams
    }

    static func seriesCategories() -> [SeriesCategory] {
        let keys: [String.LocalizationValue] = [
            "demo.series.cat.drama",
            "demo.series.cat.comedy",
            "demo.series.cat.scifi",
            "demo.series.cat.kids",
            "demo.series.cat.documentary",
            "demo.series.cat.mystery"
        ]
        return keys.enumerated().map { (i, key) in
            SeriesCategory(
                categoryId: "demo-series-\(i + 1)",
                categoryName: String(localized: key)
            )
        }
    }

    static func seriesList(categoryId: String? = nil) -> [SeriesInfo] {
        let categories = seriesCategories()
        let selected: [SeriesCategory]
        if let categoryId, !categoryId.isEmpty {
            selected = categories.filter { $0.categoryId == categoryId }
        } else {
            selected = categories
        }

        let seriesFormat = String(localized: "demo.series.format")
        var result: [SeriesInfo] = []
        var runningIndex = 1

        for (catIndex, cat) in selected.enumerated() {
            let count = 3 + (catIndex * 2 + 1) % 6
            for seriesIndex in 1...count {
                let id = "demo-s-\(runningIndex)"
                result.append(
                    SeriesInfo(
                        num: seriesIndex,
                        name: String(format: seriesFormat, seriesIndex),
                        seriesId: id,
                        cover: nil,
                        plot: demoPlot,
                        cast: demoCast,
                        director: demoDirector,
                        genre: cat.categoryName,
                        releaseDate: nil,
                        rating: nil,
                        rating5based: nil,
                        categoryIds: [cat.categoryId],
                        youtubeTrailer: nil
                    )
                )
                runningIndex += 1
            }
        }
        return result
    }

    static func shortEpg(streamId: Int, limit: Int = 50) -> [EpgProgramme] {
        let programFormat = String(localized: "demo.epg.program.format")
        let descriptionText = String(localized: "demo.epg.description")
        let count = min(max(1, limit), 3)

        let now = Date()
        let anchor = now.addingTimeInterval(-30 * 60)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

        return (0..<count).map { index in
            let start = anchor.addingTimeInterval(Double(index) * 60 * 60)
            let end = start.addingTimeInterval(60 * 60)
            let startTs = Int(start.timeIntervalSince1970)
            let endTs = Int(end.timeIntervalSince1970)
            return EpgProgramme(
                epgId: "demo-epg-\(streamId)-\(index + 1)",
                title: String(format: programFormat, index + 1),
                lang: nil,
                start: formatter.string(from: start),
                end: formatter.string(from: end),
                description: descriptionText,
                channelId: "demo-\(streamId)",
                startTimestamp: String(startTs),
                endTimestamp: String(endTs)
            )
        }
    }
}
