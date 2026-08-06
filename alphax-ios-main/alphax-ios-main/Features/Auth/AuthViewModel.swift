// AlphaX — Auth ViewModel
// Generic media-server authentication: users connect with a direct server URL
// or an M3U playlist URL. No third-party panel, no activation code, no MAC
// registration. When no credentials are present the app runs in demo mode
// powered by DemoCatalog — the "login" screen is reachable only from Settings
// or the Home demo banner.

import Foundation
import Combine
import OSLog

@MainActor
final class AuthViewModel: ObservableObject {
    @Published var xtreamServerURL: String = ""
    @Published var xtreamUsername: String = ""
    @Published var xtreamPassword: String = ""
    @Published var m3uPlaylistURL: String = ""
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var isLoggedIn: Bool = false
    @Published var userInfo: UserInfo?
    @Published var showDemoDisclaimer: Bool = false
    /// Whether a stored session can be restored without a login form.
    @Published var canRestoreSession: Bool = false
    /// Increments on every successful login — used to detect playlist change.
    @Published private(set) var loginCount: Int = 0

    init() {
        canRestoreSession = KeychainHelper.hasStoredCredentials
        isLoggedIn = false
    }

    /// Called after splash. If stored credentials exist, restore them;
    /// otherwise enter demo mode immediately (no login form is required to
    /// start using the app).
    func requireLoginForm() {
        if canRestoreSession {
            restoreSession()
        } else {
            // No server configured — catalog methods will serve DemoCatalog data.
            APIClient.shared.clearSession()
            isLoggedIn = true
        }
    }

    /// Clears the login form for a playlist change without logging out.
    func clearFormForPlaylistChange() {
        xtreamServerURL = ""
        xtreamUsername = ""
        xtreamPassword = ""
        m3uPlaylistURL = ""
        errorMessage = nil
    }

    /// Login via M3U playlist URL — parses URL to extract server/username/password.
    func loginPlaylist() async {
        errorMessage = nil
        isLoading = true
        defer { isLoading = false }

        let rawURL = m3uPlaylistURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawURL.isEmpty else {
            errorMessage = String(localized: "login.error_playlist_required")
            return
        }

        guard let components = URLComponents(string: rawURL),
              let host = components.host else {
            errorMessage = String(localized: "login.error_playlist_invalid")
            return
        }

        let queryItems = components.queryItems ?? []
        let user = queryItems.first(where: { $0.name == "username" })?.value ?? ""
        let pass = queryItems.first(where: { $0.name == "password" })?.value ?? ""

        guard !user.isEmpty, !pass.isEmpty else {
            errorMessage = String(localized: "login.error_playlist_no_creds")
            return
        }

        let scheme = components.scheme ?? "http"
        let port = components.port.map { ":\($0)" } ?? ""
        let serverURL = "\(scheme)://\(host)\(port)"
        let baseURL = "\(serverURL)/player_api.php"

        AppLogger.auth.info("loginPlaylist — parsed server=\(serverURL, privacy: .public) user=\(user, privacy: .private(mask: .hash))")

        xtreamServerURL = serverURL
        xtreamUsername = user
        xtreamPassword = pass

        await connect(baseURL: baseURL, user: user, pass: pass, logPrefix: "loginPlaylist")
    }

    /// Connect using credentials provided by the activation panel. Called once
    /// when the device transitions to `.unlockedPanel` and the admin set up
    /// preset credentials so the user does not have to type them.
    func applyPanelPreset(_ preset: PanelPreset) {
        if preset.hasXtream,
           let url = preset.xtreamServerURL,
           let user = preset.xtreamUsername,
           let pass = preset.xtreamPassword {
            xtreamServerURL = url
            xtreamUsername = user
            xtreamPassword = pass
            Task { await loginMediaServer() }
            return
        }
        if preset.hasM3U, let url = preset.m3uURL {
            m3uPlaylistURL = url
            Task { await loginPlaylist() }
            return
        }
        // Preset present but empty — fall back to normal login flow.
        requireLoginForm()
    }

    /// Direct media server login — connects to user-provided server.
    func loginMediaServer() async {
        errorMessage = nil
        isLoading = true
        defer { isLoading = false }

        let rawURL = xtreamServerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawURL.isEmpty else {
            errorMessage = String(localized: "login.error_url_required")
            return
        }
        let user = xtreamUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty else {
            errorMessage = String(localized: "login.error_user_required")
            return
        }
        guard !xtreamPassword.isEmpty else {
            errorMessage = String(localized: "login.error_pass_required")
            return
        }

        var serverURL = rawURL
        if !serverURL.lowercased().hasPrefix("http://") && !serverURL.lowercased().hasPrefix("https://") {
            serverURL = "http://\(serverURL)"
        }
        serverURL = serverURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let baseURL = "\(serverURL)/player_api.php"

        AppLogger.auth.info("loginMediaServer — attempting \(baseURL, privacy: .public) user=\(user, privacy: .private(mask: .hash))")
        await connect(baseURL: baseURL, user: user, pass: xtreamPassword, logPrefix: "loginMediaServer")
    }

    /// Restore session from Keychain (auto-login without network).
    func restoreSession() {
        errorMessage = nil
        guard let url = KeychainHelper.load(.baseURL),
              let u = KeychainHelper.loadXtreamUsername(),
              let p = KeychainHelper.loadXtreamPassword() else {
            AppLogger.auth.warning("restoreSession - missing Keychain credentials, entering demo mode")
            canRestoreSession = false
            APIClient.shared.clearSession()
            isLoggedIn = true
            return
        }
        AppSettingsStore.resetStreamFormatIfServerDefined()
        AppLogger.auth.info("restoreSession - baseURL=\(url, privacy: .public)")
        APIClient.shared.configureSession(baseURL: url, username: u, password: p)

        if let json = KeychainHelper.load(.userInfoJSON),
           let data = json.data(using: .utf8),
           let cached = try? JSONDecoder().decode(UserInfo.self, from: data) {
            userInfo = cached
            StreamFormatCache.seedFromServerFormats(cached.allowedOutputFormats)
        }

        isLoggedIn = true

        Task {
            do {
                userInfo = try await APIClient.shared.fetchUserInfo()
            } catch {
                if isSessionInvalidationError(error) {
                    handleStoredSessionInvalidation(error: error)
                } else {
                    AppLogger.auth.warning("restoreSession - background userInfo refresh failed: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    /// Re-fetch user info without clearing session.
    func reloadSession() async {
        guard KeychainHelper.hasStoredCredentials else { return }
        do {
            userInfo = try await APIClient.shared.fetchUserInfo()
        } catch {
            AppLogger.auth.warning("reloadSession — userInfo fetch failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Logout clears credentials and returns the app to demo mode (the user
    /// stays inside the app rather than being dropped on the login screen).
    func logout() {
        KeychainHelper.clearAll()
        APIClient.shared.clearSession()
        clearCatalogCaches()
        userInfo = nil
        xtreamServerURL = ""
        xtreamUsername = ""
        xtreamPassword = ""
        m3uPlaylistURL = ""
        canRestoreSession = false
        isLoggedIn = true
    }

    // MARK: - Private

    private func connect(baseURL: String, user: String, pass: String, logPrefix: String) async {
        APIClient.shared.configureSession(baseURL: baseURL, username: user, password: pass)

        do {
            let info = try await APIClient.shared.fetchUserInfo()
            userInfo = info
            if let formats = info?.allowedOutputFormats {
                StreamFormatCache.seedFromServerFormats(formats)
            }

            KeychainHelper.save(baseURL, for: .baseURL)
            KeychainHelper.saveXtreamCredentials(username: user, password: pass)

            if let data = try? JSONEncoder().encode(info), let json = String(data: data, encoding: .utf8) {
                KeychainHelper.save(json, for: .userInfoJSON)
            }

            AppLogger.auth.info("\(logPrefix, privacy: .public) — success")
            canRestoreSession = true
            loginCount += 1
            isLoggedIn = true
        } catch {
            AppLogger.auth.error("\(logPrefix, privacy: .public) — failed: \(error.localizedDescription, privacy: .public)")
            APIClient.shared.clearSession()
            errorMessage = String(localized: "login.error_xtream_failed")
        }
    }

    private func isSessionInvalidationError(_ error: Error) -> Bool {
        if let apiError = error as? APIError {
            switch apiError {
            case .authFailed, .notAuthenticated, .invalidContentType:
                return true
            case .invalidURL:
                return false
            }
        }
        return false
    }

    private func handleStoredSessionInvalidation(error: Error) {
        AppLogger.auth.warning("restoreSession - stored credentials invalid, returning to demo mode: \(error.localizedDescription, privacy: .public)")
        errorMessage = String(localized: "login.session_expired")
        APIClient.shared.clearSession()
        clearCatalogCaches()
        KeychainHelper.delete(.baseURL)
        KeychainHelper.delete(.xtreamUsername)
        KeychainHelper.delete(.xtreamPassword)
        KeychainHelper.delete(.username)
        KeychainHelper.delete(.password)
        KeychainHelper.delete(.userInfoJSON)
        userInfo = nil
        canRestoreSession = false
        // Stay logged in — demo catalog takes over.
        isLoggedIn = true
    }

    /// Clears ALL catalog caches: live TV, movies, series, URLCache, and catalog timestamp.
    private func clearCatalogCaches() {
        let defaults = UserDefaults.standard
        let prefixes = [
            "live_streams_cache_v1",
            "live_streams_cache_v1_timestamp",
            "live_categories_cache_v1",
            "live_categories_cache_v1_timestamp",
            "live_selected_category_id_v1",
            "movies_categories_cache_v1",
            "movies_categories_cache_v1_timestamp",
            "movies_all_streams_cache_v1",
            "movies_all_streams_cache_v1_timestamp",
            "movies_selected_category_id_v1",
            "series_categories_cache_v1",
            "series_categories_cache_v1_timestamp",
            "series_all_streams_cache_v1",
            "series_all_streams_cache_v1_timestamp",
            "series_selected_category_id_v1"
        ]
        for key in defaults.dictionaryRepresentation().keys {
            if prefixes.contains(where: { key.hasPrefix($0) }) {
                defaults.removeObject(forKey: key)
            }
        }
        defaults.removeObject(forKey: "catalog_last_fetched_at")
        URLCache.shared.removeAllCachedResponses()
    }
}
