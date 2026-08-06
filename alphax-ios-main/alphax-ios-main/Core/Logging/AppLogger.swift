// AlphaX — Centralized logging via OSLog
// Usage: AppLogger.network.error("message \(value, privacy: .public)")
// View logs in Console.app filtering by subsystem "com.alphax.player"

import OSLog

enum AppLogger {
    private static let subsystem = "com.alphax.player"

    /// Network requests, API responses, ATS upgrades
    static let network  = Logger(subsystem: subsystem, category: "network")

    /// Live TV category/stream loading, cache operations
    static let liveTV   = Logger(subsystem: subsystem, category: "livetv")

    /// Video playback, AVPlayer events, URL fallback chain
    static let player   = Logger(subsystem: subsystem, category: "player")

    /// Authentication flow, Keychain operations, session restore
    static let auth     = Logger(subsystem: subsystem, category: "auth")

    /// Catalog loading, caching, Movies/Series/LiveTV sync
    static let catalog  = Logger(subsystem: subsystem, category: "catalog")

    /// Generic / uncategorized
    static let general  = Logger(subsystem: subsystem, category: "general")
}
