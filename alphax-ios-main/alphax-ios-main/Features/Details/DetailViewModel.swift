// AlphaX — Detail ViewModel (VOD or Series)
// For series: load seasons/episodes
// For VOD: load detailed info (synopsis, cast, director, genre)

import Foundation
import Combine

@MainActor
final class DetailViewModel: ObservableObject {
    @Published var seriesDetails: SeriesDetailInfo?
    @Published var seasons: [String] = []
    @Published var episodesBySeason: [String: [Episode]] = [:]
    @Published var selectedSeason: String?
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    
    // VOD movie info (from get_vod_info)
    @Published var vodInfo: VodMovieInfo?
    @Published var vodMovieData: VodMovieData?

    func reset() {
        seriesDetails = nil
        seasons = []
        episodesBySeason = [:]
        selectedSeason = nil
        isLoading = false
        errorMessage = nil
        vodInfo = nil
        vodMovieData = nil
    }
    
    func loadSeriesInfo(seriesId: String, seriesName: String? = nil) async {
        errorMessage = nil
        isLoading = true
        defer { isLoading = false }
        do {
            let response = try await withTimeout(seconds: 15) {
                try await APIClient.shared.getSeriesInfo(seriesId: seriesId)
            }
            seriesDetails = response.info
            episodesBySeason = response.episodes ?? [:]

            // Track episode count for new-episodes detection
            let totalEpisodes = episodesBySeason.values.reduce(0) { $0 + $1.count }
            NewEpisodesTracker.shared.recordSnapshot(
                seriesId: seriesId,
                name: seriesName ?? "",
                poster: response.info?.cover,
                totalEpisodes: totalEpisodes
            )
            NewEpisodesTracker.shared.markAsSeen(seriesId: seriesId)

            if let apiSeasons = response.seasons, !apiSeasons.isEmpty {
                seasons = apiSeasons
                    .map(\.seasonNumber)
                    .filter { !$0.isEmpty }
                    .sorted { s1, s2 in
                        if let n1 = Int(s1), let n2 = Int(s2) { return n1 < n2 }
                        return s1 < s2
                    }
            } else {
                seasons = episodesBySeason.keys.sorted { s1, s2 in
                    if let n1 = Int(s1), let n2 = Int(s2) { return n1 < n2 }
                    return s1 < s2
                }
            }

            // Smart Resume: auto-select the season containing the last-watched episode
            let name = seriesName ?? ""
            if let preferred = PlaybackProgressStore.shared.preferredSeriesStart(seriesId: seriesId, seriesName: name) {
                let targetEpisodeId = preferred.episodeId
                for season in seasons {
                    if let episodes = episodesBySeason[season],
                       episodes.contains(where: { $0.id == targetEpisodeId }) {
                        selectedSeason = season
                        warmUpSeriesConnectionIfPossible()
                        return
                    }
                }
            }
            selectedSeason = seasons.first
            warmUpSeriesConnectionIfPossible()
        } catch {
            seriesDetails = nil
            seasons = []
            episodesBySeason = [:]
            selectedSeason = nil
            errorMessage = String(localized: "error.load_failed")
        }
    }
    
    /// Load detailed VOD info (same as webOS get_vod_info)
    func loadVodInfo(streamId: Int) async {
        errorMessage = nil
        isLoading = true
        defer { isLoading = false }
        do {
            let response = try await withTimeout(seconds: 15) {
                try await APIClient.shared.getVodInfo(vodId: streamId)
            }
            vodInfo = response.info
            vodMovieData = response.movieData
            warmUpVodConnection(streamId: streamId)
        } catch {
            vodInfo = nil
            vodMovieData = nil
            errorMessage = String(localized: "error.load_failed")
        }
    }
    
    var currentEpisodes: [Episode] {
        guard let s = selectedSeason else { return [] }
        guard let episodes = episodesBySeason[s] else { return [] }
        return episodes.sorted { ($0.episodeNum ?? 0) < ($1.episodeNum ?? 0) }
    }

    private func warmUpVodConnection(streamId: Int) {
        let candidates = StreamPlayer.vodPlaybackURLs(
            streamId: streamId,
            containerExtension: vodMovieData?.containerExtension,
            directSource: vodMovieData?.directSource
        )
        warmUpTopCandidates(from: candidates)
    }

    private func warmUpSeriesConnectionIfPossible() {
        guard let season = selectedSeason,
              let firstEpisode = episodesBySeason[season]?.sorted(by: { ($0.episodeNum ?? 0) < ($1.episodeNum ?? 0) }).first else {
            return
        }
        let candidates = StreamPlayer.seriesPlaybackURLs(
            episodeIds: firstEpisode.playbackIdentifiers,
            containerExtension: firstEpisode.containerExtension,
            directSource: firstEpisode.directSource
        )
        warmUpTopCandidates(from: candidates)
    }

    private func warmUpTopCandidates(from urls: [URL], limit: Int = 2) {
        let targets = Array(urls.prefix(max(1, limit)))
        guard !targets.isEmpty else { return }
        Task.detached(priority: .utility) {
            for url in targets {
                var request = URLRequest(url: url)
                request.httpMethod = "GET"
                request.timeoutInterval = 3
                request.setValue("bytes=0-1023", forHTTPHeaderField: "Range")
                _ = try? await URLSession.shared.data(for: request)
            }
        }
    }

    private func withTimeout<T>(
        seconds: TimeInterval,
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask {
                try await operation()
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw URLError(.timedOut)
            }

            guard let result = try await group.next() else {
                throw URLError(.unknown)
            }
            group.cancelAll()
            return result
        }
    }
}
