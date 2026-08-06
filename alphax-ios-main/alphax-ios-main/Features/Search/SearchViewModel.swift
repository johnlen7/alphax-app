// AlphaX — Global Search ViewModel
// Searches across Live, VOD, and Series (same as webOS pesquisa)

import Foundation
import Combine

@MainActor
final class SearchViewModel: ObservableObject {
    private let maxResultsPerSection = 120
    private var fallbackLiveCache: [LiveStream]?
    private var fallbackVodCache: [VodStream]?
    private var fallbackSeriesCache: [SeriesInfo]?
    private var cancellables = Set<AnyCancellable>()
    private var searchTask: Task<Void, Never>?

    @Published var query: String = ""
    @Published var isSearching: Bool = false
    @Published var liveResults: [LiveStream] = []
    @Published var vodResults: [VodStream] = []
    @Published var seriesResults: [SeriesInfo] = []
    
    var hasResults: Bool {
        !liveResults.isEmpty || !vodResults.isEmpty || !seriesResults.isEmpty
    }
    
    var totalCount: Int {
        liveResults.count + vodResults.count + seriesResults.count
    }

    init() {
        $query
            .dropFirst()
            .debounce(for: .milliseconds(500), scheduler: RunLoop.main)
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.triggerSearch()
            }
            .store(in: &cancellables)
    }

    deinit {
        searchTask?.cancel()
        fallbackLiveCache = nil
        fallbackVodCache = nil
        fallbackSeriesCache = nil
    }

    func triggerSearch() {
        searchTask?.cancel()
        searchTask = Task { [weak self] in
            await self?.search()
        }
    }

    func clearCaches() {
        fallbackLiveCache = nil
        fallbackVodCache = nil
        fallbackSeriesCache = nil
    }
    
    /// Search all content types in parallel
    func search() async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else {
            liveResults = []
            vodResults = []
            seriesResults = []
            return
        }
        
        isSearching = true
        defer { isSearching = false }
        
        async let live = searchLive(q)
        async let vod = searchVod(q)
        async let series = searchSeries(q)
        
        let (liveRes, vodRes, seriesRes) = await (live, vod, series)
        guard !Task.isCancelled else { return }
        liveResults = ParentalControl.shared.filterLiveStreams(liveRes)
        vodResults = ParentalControl.shared.filterVodStreams(vodRes)
        seriesResults = ParentalControl.shared.filterSeries(seriesRes)
    }
    
    private func searchLive(_ q: String) async -> [LiveStream] {
        do {
            let results = try await APIClient.shared.searchLiveStreams(query: q)
            return Array(results.filter { $0.name.localizedCaseInsensitiveContains(q) }.prefix(maxResultsPerSection))
        } catch {
            // Fallback for providers without server-side search support.
            if fallbackLiveCache == nil {
                fallbackLiveCache = try? await APIClient.shared.getLiveStreams(categoryId: nil)
            }
            guard let all = fallbackLiveCache else { return [] }
            return Array(all.filter { $0.name.localizedCaseInsensitiveContains(q) }.prefix(maxResultsPerSection))
        }
    }
    
    private func searchVod(_ q: String) async -> [VodStream] {
        do {
            let results = try await APIClient.shared.searchVodStreams(query: q)
            return Array(results.filter { $0.name.localizedCaseInsensitiveContains(q) }.prefix(maxResultsPerSection))
        } catch {
            if fallbackVodCache == nil {
                fallbackVodCache = try? await APIClient.shared.getVodStreams(categoryId: nil)
            }
            guard let all = fallbackVodCache else { return [] }
            return Array(all.filter { $0.name.localizedCaseInsensitiveContains(q) }.prefix(maxResultsPerSection))
        }
    }
    
    private func searchSeries(_ q: String) async -> [SeriesInfo] {
        do {
            let results = try await APIClient.shared.searchSeries(query: q)
            return Array(results.filter { $0.name.localizedCaseInsensitiveContains(q) }.prefix(maxResultsPerSection))
        } catch {
            if fallbackSeriesCache == nil {
                fallbackSeriesCache = try? await APIClient.shared.getSeries(categoryId: nil)
            }
            guard let all = fallbackSeriesCache else { return [] }
            return Array(all.filter { $0.name.localizedCaseInsensitiveContains(q) }.prefix(maxResultsPerSection))
        }
    }
}
