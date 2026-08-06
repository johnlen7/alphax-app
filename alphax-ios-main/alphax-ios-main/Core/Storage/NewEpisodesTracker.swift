// AlphaX — New Episodes Tracker
// Detects new episodes for series the user has visited.
// Stores last known episode count per series and flags when new episodes appear.

import Foundation

@MainActor
final class NewEpisodesTracker: ObservableObject {
    static let shared = NewEpisodesTracker()

    @Published private(set) var seriesWithNewEpisodes: Set<String> = []

    private var snapshots: [String: SeriesSnapshot] = [:]
    private let storageKey = "new_episodes_tracker_v1"
    private var isCheckingInProgress = false

    struct SeriesSnapshot: Codable {
        let seriesId: String
        let seriesName: String
        let seriesPoster: String?
        let totalEpisodes: Int
        let lastCheckedAt: Date
        let hasNewEpisodes: Bool
    }

    private init() {
        load()
    }

    // MARK: - Recording

    /// Called from DetailViewModel after loading series info.
    /// First visit: saves baseline. Subsequent: detects new episodes if count increased.
    func recordSnapshot(seriesId: String, name: String, poster: String?, totalEpisodes: Int) {
        if let existing = snapshots[seriesId] {
            if totalEpisodes > existing.totalEpisodes {
                snapshots[seriesId] = SeriesSnapshot(
                    seriesId: seriesId,
                    seriesName: name,
                    seriesPoster: poster ?? existing.seriesPoster,
                    totalEpisodes: totalEpisodes,
                    lastCheckedAt: Date(),
                    hasNewEpisodes: true
                )
                seriesWithNewEpisodes.insert(seriesId)
            } else {
                snapshots[seriesId] = SeriesSnapshot(
                    seriesId: seriesId,
                    seriesName: name,
                    seriesPoster: poster ?? existing.seriesPoster,
                    totalEpisodes: totalEpisodes,
                    lastCheckedAt: Date(),
                    hasNewEpisodes: existing.hasNewEpisodes
                )
            }
        } else {
            snapshots[seriesId] = SeriesSnapshot(
                seriesId: seriesId,
                seriesName: name,
                seriesPoster: poster,
                totalEpisodes: totalEpisodes,
                lastCheckedAt: Date(),
                hasNewEpisodes: false
            )
        }
        persist()
    }

    /// Called when user opens series detail — clears the "new" flag.
    func markAsSeen(seriesId: String) {
        guard let snapshot = snapshots[seriesId], snapshot.hasNewEpisodes else { return }
        snapshots[seriesId] = SeriesSnapshot(
            seriesId: snapshot.seriesId,
            seriesName: snapshot.seriesName,
            seriesPoster: snapshot.seriesPoster,
            totalEpisodes: snapshot.totalEpisodes,
            lastCheckedAt: snapshot.lastCheckedAt,
            hasNewEpisodes: false
        )
        seriesWithNewEpisodes.remove(seriesId)
        persist()
    }

    func hasNewEpisodes(seriesId: String?) -> Bool {
        guard let seriesId else { return false }
        return seriesWithNewEpisodes.contains(seriesId)
    }

    var newEpisodesCount: Int {
        seriesWithNewEpisodes.count
    }

    // MARK: - Query

    func snapshotsWithNewEpisodes() -> [SeriesSnapshot] {
        snapshots.values
            .filter(\.hasNewEpisodes)
            .sorted { $0.lastCheckedAt > $1.lastCheckedAt }
    }

    var visitedCount: Int { snapshots.count }

    // MARK: - Background Check

    /// Re-checks the most recently visited series for new episodes via API.
    /// Called on catalog load so that the Novidades category is up-to-date.
    func checkForNewEpisodes(limit: Int = 5) async {
        guard !isCheckingInProgress else { return }
        isCheckingInProgress = true
        defer { isCheckingInProgress = false }

        let candidates = snapshots.values
            .sorted { $0.lastCheckedAt < $1.lastCheckedAt }
            .prefix(limit)
            .map(\.seriesId)

        guard !candidates.isEmpty else { return }

        for seriesId in candidates {
            guard let existing = snapshots[seriesId] else { continue }
            do {
                let response = try await APIClient.shared.getSeriesInfo(seriesId: seriesId)
                let totalEpisodes = (response.episodes ?? [:]).values.reduce(0) { $0 + $1.count }
                let hasNew = totalEpisodes > existing.totalEpisodes
                snapshots[seriesId] = SeriesSnapshot(
                    seriesId: seriesId,
                    seriesName: existing.seriesName,
                    seriesPoster: existing.seriesPoster,
                    totalEpisodes: max(totalEpisodes, existing.totalEpisodes),
                    lastCheckedAt: Date(),
                    hasNewEpisodes: existing.hasNewEpisodes || hasNew
                )
                if hasNew {
                    seriesWithNewEpisodes.insert(seriesId)
                }
            } catch {
                continue
            }
        }
        persist()
    }

    // MARK: - Persistence

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([String: SeriesSnapshot].self, from: data) else {
            return
        }
        snapshots = decoded
        seriesWithNewEpisodes = Set(decoded.values.filter(\.hasNewEpisodes).map(\.seriesId))
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(snapshots) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    func clearAll() {
        snapshots = [:]
        seriesWithNewEpisodes = []
        persist()
    }
}
