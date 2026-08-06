// AlphaX — Parental Control
// PIN-based parental control matching webOS implementation.
// Filters adult content by keyword in name, category, or genre.
// Supports temporary 1-hour unlock, lockout after 3 failed PIN attempts.

import Foundation
import CryptoKit
#if canImport(UIKit)
import UIKit
#endif

final class ParentalControl: ObservableObject {
    static let shared = ParentalControl()
    
    @Published var isEnabled: Bool = false
    
    private let storageKey = "parental_control"
    private var cachedConfig: Config?
    
    struct Config: Codable {
        var enabled: Bool = false
        var pinHash: String?
        var unlockedUntil: TimeInterval?
        var failedAttempts: Int = 0
        var lockoutUntil: TimeInterval?
    }
    
    private init() {
        let config = loadConfig()
        isEnabled = config.enabled
    }
    
    // MARK: - Config Persistence
    
    private func loadConfig() -> Config {
        if let cachedConfig {
            return cachedConfig
        }

        guard let data = UserDefaults.standard.data(forKey: storageKey),
              var config = try? JSONDecoder().decode(Config.self, from: data) else {
            let emptyConfig = Config()
            cachedConfig = emptyConfig
            return emptyConfig
        }

        // One-time migration: move legacy pin hash from UserDefaults to Keychain.
        if let legacyHash = config.pinHash, !legacyHash.isEmpty {
            let alreadyMigrated = KeychainHelper.load(.parentalPinHash) != nil
            if alreadyMigrated {
                config.pinHash = nil
                if let migratedData = try? JSONEncoder().encode(config) {
                    UserDefaults.standard.set(migratedData, forKey: storageKey)
                }
            } else {
                let status = KeychainHelper.save(legacyHash, for: .parentalPinHash)
                if status == errSecSuccess || status == errSecDuplicateItem {
                    config.pinHash = nil
                    if let migratedData = try? JSONEncoder().encode(config) {
                        UserDefaults.standard.set(migratedData, forKey: storageKey)
                    }
                }
                // If Keychain save failed, keep legacy data for next attempt
            }
        }
        cachedConfig = config
        return config
    }
    
    private func saveConfig(_ config: Config) {
        var persisted = config
        // Keep hash out of UserDefaults.
        persisted.pinHash = nil
        if let data = try? JSONEncoder().encode(persisted) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
        cachedConfig = persisted
        isEnabled = persisted.enabled
    }
    
    // MARK: - PIN Hashing
    
    private func hashPin(_ pin: String) -> String {
        let digest = SHA256.hash(data: Data(pin.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func loadPinHash() -> String? {
        KeychainHelper.load(.parentalPinHash)
    }

    private func savePinHash(_ hash: String?) {
        if let hash, !hash.isEmpty {
            KeychainHelper.save(hash, for: .parentalPinHash)
        } else {
            KeychainHelper.delete(.parentalPinHash)
        }
    }
    
    // MARK: - Enable / Disable / Verify
    
    struct PinResult {
        let success: Bool
        let error: String?
    }
    
    /// Enable parental control with a 4-digit PIN
    func enable(pin: String) -> PinResult {
        guard pin.count == 4, pin.allSatisfy(\.isNumber) else {
            return PinResult(success: false, error: "PIN deve ter 4 dígitos")
        }
        var config = loadConfig()
        config.enabled = true
        savePinHash(hashPin(pin))
        config.failedAttempts = 0
        config.lockoutUntil = nil
        saveConfig(config)
        return PinResult(success: true, error: nil)
    }
    
    /// Disable parental control (requires current PIN)
    func disable(pin: String) -> PinResult {
        let verify = verifyPin(pin)
        guard verify.success else { return verify }
        
        var config = loadConfig()
        config.enabled = false
        config.unlockedUntil = nil
        savePinHash(nil)
        saveConfig(config)
        return PinResult(success: true, error: nil)
    }
    
    /// Verify PIN
    func verifyPin(_ pin: String) -> PinResult {
        var config = loadConfig()
        
        // Check lockout
        if let lockoutUntil = config.lockoutUntil, Date().timeIntervalSince1970 < lockoutUntil {
            let remaining = Int(ceil((lockoutUntil - Date().timeIntervalSince1970) / 60))
            return PinResult(success: false, error: "Bloqueado. Tente em \(remaining) min.")
        }
        
        guard pin.count == 4 else {
            return PinResult(success: false, error: "PIN inválido")
        }
        
        guard let storedHash = loadPinHash(), !storedHash.isEmpty else {
            return PinResult(success: false, error: "PIN não configurado")
        }

        if hashPin(pin) == storedHash {
            config.failedAttempts = 0
            config.lockoutUntil = nil
            saveConfig(config)
            return PinResult(success: true, error: nil)
        }
        
        // Wrong PIN
        config.failedAttempts += 1
        if config.failedAttempts >= 3 {
            config.lockoutUntil = Date().timeIntervalSince1970 + 5 * 60 // 5 min lockout
            config.failedAttempts = 0
            saveConfig(config)
            return PinResult(success: false, error: "Muitas tentativas. Bloqueado por 5 min.")
        }
        saveConfig(config)
        return PinResult(success: false, error: "PIN incorreto. Tentativas: \(3 - config.failedAttempts)")
    }
    
    /// Unlock temporarily for 1 hour
    func unlockTemporarily(pin: String) -> PinResult {
        let verify = verifyPin(pin)
        guard verify.success else { return verify }
        
        var config = loadConfig()
        config.unlockedUntil = Date().timeIntervalSince1970 + 3600 // 1 hour
        saveConfig(config)
        return PinResult(success: true, error: nil)
    }
    
    /// Is parental control active (enabled AND not temporarily unlocked)?
    var isActive: Bool {
        let config = loadConfig()
        guard config.enabled else { return false }
        if let unlock = config.unlockedUntil, Date().timeIntervalSince1970 < unlock {
            return false
        }
        return true
    }
    
    /// Reset all parental control settings
    func reset() {
        UserDefaults.standard.removeObject(forKey: storageKey)
        KeychainHelper.delete(.parentalPinHash)
        cachedConfig = Config()
        isEnabled = false
    }
    
    // MARK: - Content Filtering

    private let adultKeywords = [
        "xxx", "adult", "adulto", "18+", "+18", "erotic",
        "erotico", "erótico"
    ]
    
    /// Check if a name/category/genre contains adult keywords
    func isAdultContent(name: String?, categoryName: String? = nil, genre: String? = nil) -> Bool {
        let fields = [name, categoryName, genre].compactMap { $0?.lowercased() }
        for field in fields {
            for keyword in adultKeywords {
                if field.contains(keyword) { return true }
            }
        }
        return false
    }
    
    /// Filter adult items from a live stream array
    func filterLiveStreams(_ streams: [LiveStream]) -> [LiveStream] {
        guard isActive else { return streams }
        return streams.filter { !isAdultContent(name: $0.name, categoryName: $0.categoryName) }
    }

    /// Filter adult categories from live category array
    func filterLiveCategories(_ categories: [LiveCategory]) -> [LiveCategory] {
        guard isActive else { return categories }
        return categories.filter { !isAdultCategory(name: $0.categoryName) }
    }
    
    /// Filter adult items from a VOD array
    func filterVodStreams(_ streams: [VodStream]) -> [VodStream] {
        guard isActive else { return streams }
        return streams.filter { !isAdultContent(name: $0.name) }
    }
    
    /// Filter adult items from a series array
    func filterSeries(_ series: [SeriesInfo]) -> [SeriesInfo] {
        guard isActive else { return series }
        return series.filter { !isAdultContent(name: $0.name, genre: $0.genre) }
    }
    
    /// Filter adult categories
    func isAdultCategory(name: String?) -> Bool {
        guard let n = name?.lowercased() else { return false }
        let catKeywords = ["xxx", "adult", "adulto", "18+", "+18", "porn", "erotic", "erotico", "erótico"]
        return catKeywords.contains { n.contains($0) }
    }
}

enum StreamFormatPreference: String, CaseIterable, Identifiable {
    case automatic
    case m3u8
    case ts
    case mp4

    var id: String { rawValue }
}

enum TimeFormatPreference: String, CaseIterable, Identifiable {
    case twentyFour
    case twelve

    var id: String { rawValue }
}

enum ContentLayoutPreference: String, CaseIterable, Identifiable {
    case standard
    case compact

    var id: String { rawValue }
}

enum PlaybackModePreference: String, CaseIterable, Identifiable {
    case automatic
    case manual

    var id: String { rawValue }
}

enum PlayerTypePreference: String, CaseIterable, Identifiable {
    case alphaX
    case native
    case vlc

    var id: String { rawValue }

    /// Cases visible in Settings UI. VLC only appears when MobileVLCKit is available.
    static var availableCases: [PlayerTypePreference] {
        #if canImport(MobileVLCKit)
        return allCases
        #else
        return allCases.filter { $0 != .vlc }
        #endif
    }
}

enum HiddenCategoryType: String, CaseIterable, Identifiable {
    case live
    case vod
    case series

    var id: String { rawValue }

    fileprivate var storageKey: String {
        switch self {
        case .live: return AppSettingsStore.Keys.hiddenLiveCategoryIds
        case .vod: return AppSettingsStore.Keys.hiddenVodCategoryIds
        case .series: return AppSettingsStore.Keys.hiddenSeriesCategoryIds
        }
    }
}

struct ChannelHistoryEntry: Codable, Identifiable {
    let streamId: Int
    let name: String
    let watchedAt: Date

    var id: Int { streamId }
}

enum AppSettingsStore {
    // Temporary stability gate for homologation: always use automatic playback fallback.
    static let forceAutomaticPlaybackModeForStability = true

    enum Keys {
        static let streamFormat = "settings.stream_format"
        static let timeFormat = "settings.time_format"
        static let contentLayout = "settings.content_layout"
        static let playbackMode = "settings.playback_mode"
        static let allowInsecureMediaFallback = "settings.allow_insecure_media_fallback"
        static let hiddenLiveCategoryIds = "settings.hidden_live_category_ids"
        static let hiddenVodCategoryIds = "settings.hidden_vod_category_ids"
        static let hiddenSeriesCategoryIds = "settings.hidden_series_category_ids"
        static let channelHistory = "settings.channel_history"
        static let favoriteLiveStreamIds = "settings.favorite_live_stream_ids"
        static let serverDeviceKey = "settings.server_device_key"
        static let playerType = "settings.player_type"
    }

    static var streamFormat: StreamFormatPreference {
        let raw = UserDefaults.standard.string(forKey: Keys.streamFormat)
        return StreamFormatPreference(rawValue: raw ?? "") ?? .automatic
    }

    static func resetStreamFormatIfServerDefined() {
        let raw = UserDefaults.standard.string(forKey: Keys.streamFormat) ?? ""
        if raw == StreamFormatPreference.m3u8.rawValue || raw == StreamFormatPreference.ts.rawValue {
            UserDefaults.standard.set(StreamFormatPreference.automatic.rawValue, forKey: Keys.streamFormat)
        }
    }

    static var timeFormat: TimeFormatPreference {
        let raw = UserDefaults.standard.string(forKey: Keys.timeFormat)
        return TimeFormatPreference(rawValue: raw ?? "") ?? .twentyFour
    }

    static var contentLayout: ContentLayoutPreference {
        let raw = UserDefaults.standard.string(forKey: Keys.contentLayout)
        return ContentLayoutPreference(rawValue: raw ?? "") ?? .standard
    }

    static var playbackMode: PlaybackModePreference {
        if forceAutomaticPlaybackModeForStability {
            return .automatic
        }
        let raw = UserDefaults.standard.string(forKey: Keys.playbackMode)
        return PlaybackModePreference(rawValue: raw ?? "") ?? .automatic
    }

    static var allowInsecureMediaFallback: Bool {
        UserDefaults.standard.bool(forKey: Keys.allowInsecureMediaFallback)
    }

    static func hiddenCategoryIDs(for type: HiddenCategoryType) -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: type.storageKey) ?? [])
    }

    static func setHiddenCategoryIDs(_ ids: Set<String>, for type: HiddenCategoryType) {
        UserDefaults.standard.set(Array(ids).sorted(), forKey: type.storageKey)
    }

    static func hiddenCount(for type: HiddenCategoryType) -> Int {
        hiddenCategoryIDs(for: type).count
    }

    static func recordChannelHistory(streamId: Int, name: String) {
        var entries = channelHistory()
        entries.removeAll { $0.streamId == streamId }
        entries.insert(
            ChannelHistoryEntry(streamId: streamId, name: name, watchedAt: Date()),
            at: 0
        )
        if entries.count > 120 {
            entries = Array(entries.prefix(120))
        }
        persistChannelHistory(entries)
    }

    static func channelHistory() -> [ChannelHistoryEntry] {
        guard let data = UserDefaults.standard.data(forKey: Keys.channelHistory),
              let decoded = try? JSONDecoder().decode([ChannelHistoryEntry].self, from: data) else {
            return []
        }
        return decoded
    }

    static func clearChannelHistory() {
        UserDefaults.standard.removeObject(forKey: Keys.channelHistory)
    }

    static var favoriteLiveStreamIDs: Set<Int> {
        Set(UserDefaults.standard.array(forKey: Keys.favoriteLiveStreamIds) as? [Int] ?? [])
    }

    static func isFavoriteLiveStream(_ streamId: Int) -> Bool {
        favoriteLiveStreamIDs.contains(streamId)
    }

    @discardableResult
    static func toggleFavoriteLiveStream(_ streamId: Int) -> Bool {
        var updated = favoriteLiveStreamIDs
        if updated.contains(streamId) {
            updated.remove(streamId)
        } else {
            updated.insert(streamId)
        }
        UserDefaults.standard.set(Array(updated).sorted(), forKey: Keys.favoriteLiveStreamIds)
        return updated.contains(streamId)
    }

    static func saveServerDeviceKey(_ key: String?) {
        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            UserDefaults.standard.removeObject(forKey: Keys.serverDeviceKey)
        } else {
            UserDefaults.standard.set(trimmed, forKey: Keys.serverDeviceKey)
        }
    }

    static func resolvedDeviceKey() -> String {
        if let key = UserDefaults.standard.string(forKey: Keys.serverDeviceKey),
           !key.isEmpty {
            return key
        }
        #if canImport(UIKit)
        if let idfv = UIDevice.current.identifierForVendor?.uuidString,
           !idfv.isEmpty {
            return idfv
        }
        #endif
        return "indisponível"
    }

    static func macAddressPresentation() -> String {
        let seed = resolvedDeviceKey()
        guard !seed.isEmpty else { return "--:--:--:--:--:--" }
        let digest = SHA256.hash(data: Data(seed.utf8))
        let bytes = Array(digest.prefix(6))
        return bytes
            .map { String(format: "%02x", $0) }
            .joined(separator: ":")
    }

    private static func persistChannelHistory(_ entries: [ChannelHistoryEntry]) {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        UserDefaults.standard.set(data, forKey: Keys.channelHistory)
    }
}

enum PlaybackRecordKind: String, Codable {
    case movie
    case series
}

struct PlaybackNextEpisode: Codable {
    let episodeId: String
    let title: String?
    let seasonNumber: String?
    let episodeNumber: Int?
}

struct PlaybackProgressContext {
    let kind: PlaybackRecordKind
    let key: String
    let contentId: String
    let contentName: String
    let contentPoster: String?
    let episodeId: String?
    let episodeTitle: String?
    let seasonNumber: String?
    let episodeNumber: Int?
    let nextEpisode: PlaybackNextEpisode?

    static func movie(streamId: Int, name: String, poster: String?) -> PlaybackProgressContext {
        PlaybackProgressContext(
            kind: .movie,
            key: PlaybackProgressStore.movieKey(streamId: streamId),
            contentId: String(streamId),
            contentName: name,
            contentPoster: poster,
            episodeId: nil,
            episodeTitle: nil,
            seasonNumber: nil,
            episodeNumber: nil,
            nextEpisode: nil
        )
    }

    static func series(
        seriesId: String?,
        seriesName: String,
        poster: String?,
        episode: Episode,
        seasonNumber: String?,
        nextEpisode: PlaybackNextEpisode?
    ) -> PlaybackProgressContext {
        let trimmedSeriesId = seriesId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let contentId = (trimmedSeriesId?.isEmpty == false ? trimmedSeriesId : nil) ?? seriesName
        return PlaybackProgressContext(
            kind: .series,
            key: PlaybackProgressStore.seriesKey(seriesId: trimmedSeriesId, seriesName: seriesName),
            contentId: contentId,
            contentName: seriesName,
            contentPoster: poster,
            episodeId: episode.id,
            episodeTitle: episode.title,
            seasonNumber: seasonNumber,
            episodeNumber: episode.episodeNum,
            nextEpisode: nextEpisode
        )
    }
}

struct PlaybackProgressRecord: Codable, Identifiable {
    let key: String
    let kind: PlaybackRecordKind
    let contentId: String
    let contentName: String
    let contentPoster: String?
    let episodeId: String?
    let episodeTitle: String?
    let seasonNumber: String?
    let episodeNumber: Int?
    let nextEpisode: PlaybackNextEpisode?
    var watchedSeconds: Double
    var durationSeconds: Double
    var updatedAt: Date

    var id: String { key }

    var progressPercent: Double {
        guard durationSeconds > 0 else { return 0 }
        return min(max((watchedSeconds / durationSeconds) * 100, 0), 100)
    }
}

@MainActor
final class PlaybackProgressStore: ObservableObject {
    static let shared = PlaybackProgressStore()

    static let minimumWatchSeconds: Double = 10
    static let completionThresholdPercent: Double = 90

    @Published private(set) var records: [PlaybackProgressRecord] = []

    private let storageKey = "playback_progress_records_v1"
    private var recordsByKey: [String: PlaybackProgressRecord] = [:]
    private var lastPersistCheckpointByKey: [String: Double] = [:]
    private var lastPublishDate: Date = .distantPast

    private init() {
        load()
    }

    nonisolated static func movieKey(streamId: Int) -> String {
        "movie:\(streamId)"
    }

    nonisolated static func seriesKey(seriesId: String?, seriesName: String) -> String {
        let trimmedId = seriesId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedId.isEmpty {
            return "series:\(trimmedId)"
        }
        return "series:\(normalizedKeyComponent(seriesName))"
    }

    func clearAll() {
        recordsByKey = [:]
        lastPersistCheckpointByKey = [:]
        publishRecords()
        persist()
    }

    func clearMovies() {
        recordsByKey = recordsByKey.filter { $0.value.kind != .movie }
        lastPersistCheckpointByKey = lastPersistCheckpointByKey.filter { recordsByKey[$0.key] != nil }
        publishRecords()
        persist()
    }

    func clearSeries() {
        recordsByKey = recordsByKey.filter { $0.value.kind != .series }
        lastPersistCheckpointByKey = lastPersistCheckpointByKey.filter { recordsByKey[$0.key] != nil }
        publishRecords()
        persist()
    }

    func updateProgress(
        context: PlaybackProgressContext,
        watchedSeconds: Double,
        durationSeconds: Double
    ) {
        guard watchedSeconds.isFinite, durationSeconds.isFinite, durationSeconds > 0 else { return }

        let clampedWatched = min(max(watchedSeconds, 0), durationSeconds)
        let percent = (clampedWatched / durationSeconds) * 100

        switch context.kind {
        case .movie:
            if clampedWatched <= Self.minimumWatchSeconds || percent >= Self.completionThresholdPercent {
                removeRecord(forKey: context.key)
                return
            }
        case .series:
            if clampedWatched <= Self.minimumWatchSeconds {
                removeRecord(forKey: context.key)
                return
            }
        }

        let previous = recordsByKey[context.key]
        let updated = PlaybackProgressRecord(
            key: context.key,
            kind: context.kind,
            contentId: context.contentId,
            contentName: context.contentName,
            contentPoster: context.contentPoster,
            episodeId: context.episodeId,
            episodeTitle: context.episodeTitle,
            seasonNumber: context.seasonNumber,
            episodeNumber: context.episodeNumber,
            nextEpisode: context.nextEpisode,
            watchedSeconds: clampedWatched,
            durationSeconds: durationSeconds,
            updatedAt: Date()
        )
        let isNewEntry = previous == nil
        recordsByKey[context.key] = updated
        if isNewEntry {
            evictOldestContinueItemsIfNeeded(kind: context.kind)
        }
        publishRecordsThrottled()

        let previousCheckpoint = lastPersistCheckpointByKey[context.key] ?? previous?.watchedSeconds ?? -1
        let shouldPersist = previous == nil
            || abs(clampedWatched - previousCheckpoint) >= 5
            || percent >= (Self.completionThresholdPercent - 0.5)
        if shouldPersist {
            lastPersistCheckpointByKey[context.key] = clampedWatched
            persist()
        }
    }

    func resumeSecondsForMovie(streamId: Int) -> Double? {
        let key = Self.movieKey(streamId: streamId)
        guard let record = recordsByKey[key] else { return nil }
        let percent = record.progressPercent
        guard record.watchedSeconds > Self.minimumWatchSeconds, percent < Self.completionThresholdPercent else {
            return nil
        }
        return record.watchedSeconds
    }

    func preferredSeriesStart(seriesId: String?, seriesName: String) -> (episodeId: String, resumeSeconds: Double)? {
        let key = Self.seriesKey(seriesId: seriesId, seriesName: seriesName)
        guard let record = recordsByKey[key] else { return nil }
        guard record.watchedSeconds > Self.minimumWatchSeconds else { return nil }

        if record.progressPercent >= Self.completionThresholdPercent {
            if let next = record.nextEpisode {
                return (next.episodeId, 0)
            }
            return nil
        }

        guard let episodeId = record.episodeId else { return nil }
        return (episodeId, record.watchedSeconds)
    }

    func resumeSecondsForSeriesEpisode(seriesId: String?, seriesName: String, episodeId: String) -> Double? {
        guard let preferred = preferredSeriesStart(seriesId: seriesId, seriesName: seriesName) else {
            return nil
        }
        guard preferred.episodeId == episodeId, preferred.resumeSeconds > Self.minimumWatchSeconds else {
            return nil
        }
        return preferred.resumeSeconds
    }

    func progressPercentForEpisode(seriesId: String?, seriesName: String, episodeId: String) -> Double? {
        let key = Self.seriesKey(seriesId: seriesId, seriesName: seriesName)
        guard let record = recordsByKey[key],
              record.episodeId == episodeId,
              record.watchedSeconds > Self.minimumWatchSeconds else {
            return nil
        }
        return record.progressPercent
    }

    func progressPercentForMovie(streamId: Int) -> Double? {
        let key = Self.movieKey(streamId: streamId)
        guard let record = recordsByKey[key],
              record.watchedSeconds > Self.minimumWatchSeconds else {
            return nil
        }
        return record.progressPercent
    }

    func progressPercentForSeries(seriesId: String?, seriesName: String) -> Double? {
        let key = Self.seriesKey(seriesId: seriesId, seriesName: seriesName)
        guard let record = recordsByKey[key],
              record.watchedSeconds > Self.minimumWatchSeconds else {
            return nil
        }
        return record.progressPercent
    }

    func lastWatchedEpisodeLabel(seriesId: String?, seriesName: String) -> String? {
        let key = Self.seriesKey(seriesId: seriesId, seriesName: seriesName)
        guard let record = recordsByKey[key],
              record.watchedSeconds > Self.minimumWatchSeconds else {
            return nil
        }
        if let season = record.seasonNumber, let ep = record.episodeNumber {
            return "T\(season) E\(ep)"
        }
        return nil
    }

    func continueWatchingSubtitleForSeries(seriesId: String?, seriesName: String) -> String? {
        let key = Self.seriesKey(seriesId: seriesId, seriesName: seriesName)
        guard let record = recordsByKey[key],
              record.watchedSeconds > Self.minimumWatchSeconds else {
            return nil
        }
        let percent = Int(record.progressPercent.rounded())
        if let season = record.seasonNumber, let ep = record.episodeNumber {
            return "T\(season) E\(ep) · \(percent)%"
        }
        return "\(percent)%"
    }

    func continueWatchingSubtitleForMovie(streamId: Int) -> String? {
        let key = Self.movieKey(streamId: streamId)
        guard let record = recordsByKey[key],
              record.watchedSeconds > Self.minimumWatchSeconds else {
            return nil
        }
        let percent = Int(record.progressPercent.rounded())
        return "\(percent)%"
    }

    func markEpisodeAsWatched(seriesId: String?, seriesName: String, episodeId: String,
                              contentPoster: String?, seasonNumber: String?, episodeNumber: Int?,
                              nextEpisode: PlaybackNextEpisode?) {
        let key = Self.seriesKey(seriesId: seriesId, seriesName: seriesName)
        let record = PlaybackProgressRecord(
            key: key,
            kind: .series,
            contentId: seriesId ?? seriesName,
            contentName: seriesName,
            contentPoster: contentPoster,
            episodeId: episodeId,
            episodeTitle: nil,
            seasonNumber: seasonNumber,
            episodeNumber: episodeNumber,
            nextEpisode: nextEpisode,
            watchedSeconds: 100,
            durationSeconds: 100,
            updatedAt: Date()
        )
        recordsByKey[key] = record
        publishRecords()
        persist()
    }

    func markEpisodeAsUnwatched(seriesId: String?, seriesName: String) {
        let key = Self.seriesKey(seriesId: seriesId, seriesName: seriesName)
        guard recordsByKey.removeValue(forKey: key) != nil else { return }
        lastPersistCheckpointByKey.removeValue(forKey: key)
        publishRecords()
        persist()
    }

    static let continueWatchingLimit = 15

    func localContinueItemsForMovies() -> [AlphaXContinueItem] {
        Array(localContinueItems().filter { $0.content_type == "movie" }.prefix(Self.continueWatchingLimit))
    }

    func localContinueItemsForSeries() -> [AlphaXContinueItem] {
        Array(localContinueItems().filter { $0.content_type == "series" }.prefix(Self.continueWatchingLimit))
    }

    func removeContinueItem(contentId: String?, contentType: String) {
        guard let contentId, !contentId.isEmpty else { return }
        let targetKey: String
        if contentType == "movie" {
            if let streamId = Int(contentId) {
                targetKey = Self.movieKey(streamId: streamId)
            } else {
                return
            }
        } else {
            targetKey = Self.seriesKey(seriesId: contentId, seriesName: "")
        }
        guard recordsByKey.removeValue(forKey: targetKey) != nil else { return }
        lastPersistCheckpointByKey.removeValue(forKey: targetKey)
        publishRecords()
        persist()
    }

    func localContinueItems() -> [AlphaXContinueItem] {
        records
            .sorted { $0.updatedAt > $1.updatedAt }
            .compactMap { record in
                switch record.kind {
                case .movie:
                    let percent = record.progressPercent
                    guard record.watchedSeconds > Self.minimumWatchSeconds,
                          percent < Self.completionThresholdPercent else {
                        return nil
                    }
                    return AlphaXContinueItem(
                        content_id: record.contentId,
                        content_type: "movie",
                        content_name: record.contentName,
                        content_poster: record.contentPoster,
                        progress_percent: percent,
                        watch_position: Int(record.watchedSeconds),
                        episode_id: nil
                    )

                case .series:
                    guard record.watchedSeconds > Self.minimumWatchSeconds else { return nil }
                    let percent = record.progressPercent

                    if percent >= Self.completionThresholdPercent {
                        guard let next = record.nextEpisode else { return nil }
                        return AlphaXContinueItem(
                            content_id: record.contentId,
                            content_type: "series",
                            content_name: record.contentName,
                            content_poster: record.contentPoster,
                            progress_percent: 0,
                            watch_position: 0,
                            episode_id: next.episodeId
                        )
                    }

                    guard let episodeId = record.episodeId else { return nil }
                    return AlphaXContinueItem(
                        content_id: record.contentId,
                        content_type: "series",
                        content_name: record.contentName,
                        content_poster: record.contentPoster,
                        progress_percent: percent,
                        watch_position: Int(record.watchedSeconds),
                        episode_id: episodeId
                    )
                }
            }
    }

    private func removeRecord(forKey key: String) {
        guard recordsByKey.removeValue(forKey: key) != nil else { return }
        lastPersistCheckpointByKey.removeValue(forKey: key)
        publishRecords()
        persist()
    }

    private func evictOldestContinueItemsIfNeeded(kind: PlaybackRecordKind) {
        let matching = records
            .filter { $0.kind == kind && $0.watchedSeconds > Self.minimumWatchSeconds }
            .sorted { $0.updatedAt > $1.updatedAt }
        guard matching.count > Self.continueWatchingLimit else { return }
        let toRemove = matching.suffix(from: Self.continueWatchingLimit)
        for record in toRemove {
            recordsByKey.removeValue(forKey: record.key)
            lastPersistCheckpointByKey.removeValue(forKey: record.key)
        }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([PlaybackProgressRecord].self, from: data) else {
            recordsByKey = [:]
            publishRecords()
            return
        }

        recordsByKey = Dictionary(uniqueKeysWithValues: decoded.map { ($0.key, $0) })
        publishRecords()
    }

    private func publishRecords() {
        records = recordsByKey.values.sorted { $0.updatedAt > $1.updatedAt }
    }

    private func publishRecordsThrottled() {
        let now = Date()
        guard now.timeIntervalSince(lastPublishDate) >= 3.0 else { return }
        lastPublishDate = now
        publishRecords()
    }

    private func persist() {
        let values = recordsByKey.values.sorted { $0.updatedAt > $1.updatedAt }
        if let data = try? JSONEncoder().encode(values) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    nonisolated private static func normalizedKeyComponent(_ value: String) -> String {
        value
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "\\s+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }
}

// MARK: - Local catalog types (inlined from LocalCatalogTypes.swift)
// Favorites and progress are persisted locally via UserDefaults; no remote
// synchronization is performed.

struct AlphaXFavoriteItem: Codable, Identifiable {
    let content_id: String?
    let content_type: String?
    let content_name: String?
    let content_poster: String?
    let added_at: TimeInterval?

    var id: String { (content_type ?? "") + "/" + (content_id ?? UUID().uuidString) }

    init(
        content_id: String?,
        content_type: String?,
        content_name: String?,
        content_poster: String?,
        added_at: TimeInterval? = nil
    ) {
        self.content_id = content_id
        self.content_type = content_type
        self.content_name = content_name
        self.content_poster = content_poster
        self.added_at = added_at
    }
}

struct AlphaXContinueItem: Codable, Identifiable {
    let content_id: String?
    let content_type: String?
    let content_name: String?
    let content_poster: String?
    let progress_percent: Double?
    let watch_position: Int?
    let episode_id: String?

    var id: String { (content_type ?? "") + "/" + (content_id ?? UUID().uuidString) }
}

/// Local UserDefaults-backed favorites for movies and series.
/// Live channel favorites live in ParentalControl.favoriteLiveStreamIDs.
enum LocalFavoritesStore {
    private static let defaults = UserDefaults.standard
    private static let key = "local_favorite_items_v1"

    static func all() -> [AlphaXFavoriteItem] {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([AlphaXFavoriteItem].self, from: data) else {
            return []
        }
        return decoded.sorted { ($0.added_at ?? 0) > ($1.added_at ?? 0) }
    }

    static func isFavorite(contentId: String?, contentType: String?) -> Bool {
        guard let contentId, !contentId.isEmpty else { return false }
        return all().contains { $0.content_id == contentId && $0.content_type == contentType }
    }

    @discardableResult
    static func toggle(contentId: String?, contentType: String?, contentName: String?, contentPoster: String?) -> Bool {
        guard let contentId, !contentId.isEmpty else { return false }
        var items = all()
        if let idx = items.firstIndex(where: { $0.content_id == contentId && $0.content_type == contentType }) {
            items.remove(at: idx)
            persist(items)
            return false
        }
        items.append(
            AlphaXFavoriteItem(
                content_id: contentId,
                content_type: contentType,
                content_name: contentName,
                content_poster: contentPoster,
                added_at: Date().timeIntervalSince1970
            )
        )
        persist(items)
        return true
    }

    static func remove(contentId: String?, contentType: String?) {
        guard let contentId, !contentId.isEmpty else { return }
        let items = all().filter { !($0.content_id == contentId && $0.content_type == contentType) }
        persist(items)
    }

    private static func persist(_ items: [AlphaXFavoriteItem]) {
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: key)
        }
    }
}
