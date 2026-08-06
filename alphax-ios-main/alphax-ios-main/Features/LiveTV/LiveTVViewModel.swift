import Foundation
import Combine
import OSLog

@MainActor
final class LiveTVViewModel: ObservableObject {
    static let allCategoryId = "__all__"
    static let favoritesCategoryId = "__favorites__"
    static let recentsCategoryId = "__recents__"
    static let namedCategoryPrefix = "__name__:"

    @Published var categories: [LiveCategory] = []

    /// True once real provider categories (beyond Todos/Favoritos/Recentes) are loaded.
    var hasRealCategories: Bool {
        categories.contains(where: { !Self.isVirtualCategory($0.id) })
    }
    @Published var streams: [LiveStream] = []
    @Published var selectedCategoryId: String?
    @Published var selectedStream: LiveStream?
    @Published var epg: [EpgProgramme] = []
    @Published var isEpgLoading: Bool = false
    @Published var searchText: String = ""
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var streamError: String?
    @Published var streamReloadToken = UUID()
    @Published private(set) var streamPlayToken = UUID()
    @Published private(set) var selectedStreamPlaybackURLs: [URL] = []

    private var allStreamsCache: [LiveStream] = []
    private var categoryNameById: [String: String] = [:]
    private var activeSessionFingerprint: String?
    private var didCleanupLegacyCacheKeys = false
    private var didPerformLaunchAutoSelection = false
    private var lastParentalActiveState: Bool?
    private var epgTask: Task<Void, Never>?
    private let useSimplifiedLiveLoading = true
    private let isEpgEnabled = true
    var epgLoader: @Sendable (Int, Int) async throws -> [EpgProgramme] = { streamId, limit in
        try await APIClient.shared.getShortEpg(streamId: streamId, limit: limit)
    }

    private static let streamsCacheKeyPrefix = "live_streams_cache_v1"
    private static let streamsCacheTimestampKeyPrefix = "live_streams_cache_v1_timestamp"
    private static let categoriesCacheKeyPrefix = "live_categories_cache_v1"
    private static let categoriesCacheTimestampKeyPrefix = "live_categories_cache_v1_timestamp"
    private static let selectedCategoryKeyPrefix = "live_selected_category_id_v1"
    private static let legacyStreamsCacheKey = "live_streams_cache_v1"
    private static let legacyStreamsCacheTimestampKey = "live_streams_cache_v1_timestamp"
    private static let legacyCategoriesCacheKey = "live_categories_cache_v1"
    private static let legacyCategoriesCacheTimestampKey = "live_categories_cache_v1_timestamp"
    private static let legacySelectedCategoryKey = "live_selected_category_id_v1"
    private static let streamsCacheTTL: TimeInterval = 24 * 60 * 60     // 24 hours
    private static let categoriesCacheTTL: TimeInterval = 24 * 60 * 60  // 24 hours
    private static let categoriesRequestTimeout: TimeInterval = 12
    private static let streamsRequestTimeout: TimeInterval = 30
    private static let categoryStreamsRequestTimeout: TimeInterval = 12

    private struct CachedLiveCategory: Codable {
        let categoryId: String
        let categoryName: String

        init(_ category: LiveCategory) {
            categoryId = category.id
            categoryName = category.categoryName
        }

        var model: LiveCategory {
            LiveCategory(categoryId: categoryId, categoryName: categoryName)
        }
    }

    private struct CachedLiveStream: Codable {
        let num: Int?
        let name: String
        let streamType: String?
        let streamId: Int
        let streamIcon: String?
        let epgChannelId: String?
        let added: String?
        let categoryIds: [String]?
        let categoryName: String?
        let containerExtension: String?
        let directSource: String?

        init(_ stream: LiveStream) {
            num = stream.num
            name = stream.name
            streamType = stream.streamType
            streamId = stream.streamId
            streamIcon = stream.streamIcon
            epgChannelId = stream.epgChannelId
            added = stream.added
            categoryIds = stream.categoryIds
            categoryName = stream.categoryName
            containerExtension = stream.containerExtension
            directSource = stream.directSource
        }

        var model: LiveStream {
            LiveStream(
                cachedNum: num,
                cachedName: name,
                cachedStreamType: streamType,
                cachedStreamId: streamId,
                cachedStreamIcon: streamIcon,
                cachedEpgChannelId: epgChannelId,
                cachedAdded: added,
                cachedCategoryIds: categoryIds,
                cachedCategoryName: categoryName,
                cachedContainerExtension: containerExtension,
                cachedDirectSource: directSource
            )
        }
    }

    var filteredStreams: [LiveStream] {
        var list = streams
        let hiddenCategories = Set(AppSettingsStore.hiddenCategoryIDs(for: .live).map(normalizedCategoryID))
        if !hiddenCategories.isEmpty {
            list = list.filter { stream in
                let streamCategories = Set((stream.categoryIds ?? []).map(normalizedCategoryID).filter { !$0.isEmpty })
                return streamCategories.isEmpty || streamCategories.isDisjoint(with: hiddenCategories)
            }
        }
        if !searchText.isEmpty {
            list = list.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
        }
        return list
    }

    var selectedCategoryName: String {
        if let selectedCategoryId,
           let category = categories.first(where: { $0.id == selectedCategoryId }) {
            return category.categoryName
        }
        return String(localized: "live.all")
    }

    func isFavorite(_ stream: LiveStream) -> Bool {
        AppSettingsStore.isFavoriteLiveStream(stream.streamId)
    }

    func resetCatalogCache(clearPersistedCache: Bool = true) {
        epgTask?.cancel()
        epgTask = nil
        categories = []
        streams = []
        allStreamsCache = []
        selectedCategoryId = nil
        selectedStream = nil
        selectedStreamPlaybackURLs = []
        categoryNameById = [:]
        epg = []
        streamError = nil
        errorMessage = nil
        isLoading = false
        searchText = ""
        streamReloadToken = UUID()

        if clearPersistedCache {
            clearPersistedLiveCaches()
        }
    }

    func prepareForEntry(resetSearch: Bool = true) {
        syncSessionContextIfNeeded()
        errorMessage = nil
        streamError = nil
        let parentalActive = ParentalControl.shared.isActive

        if let launchCategoryId = launchArgumentValue(named: "-debug_live_category_id") {
            selectedCategoryId = launchCategoryId
            persistSelectedCategoryId(launchCategoryId)
            AppLogger.liveTV.info("launchAutomation — forcing live category id=\(launchCategoryId, privacy: .public)")
        }

        if resetSearch {
            let trimmedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedSearch.isEmpty {
                AppLogger.liveTV.info("prepareForEntry — clearing previous live search")
                searchText = ""
            }
        }

        if lastParentalActiveState != parentalActive {
            lastParentalActiveState = parentalActive
            let hiddenCategories = Set(AppSettingsStore.hiddenCategoryIDs(for: .live).map(normalizedCategoryID))
            let cachedStreamsSnapshot = allStreamsCache
            categories = withVirtualCategories(
                buildCategoriesFromStreams(cachedStreamsSnapshot, hiddenCategoryIds: hiddenCategories)
            )
            if !cachedStreamsSnapshot.isEmpty {
                Task { [cachedStreamsSnapshot] in
                    await loadStreams(prefetchedAllStreams: cachedStreamsSnapshot, updateLoading: false)
                }
            }
        }

        AppLogger.liveTV.info("prepareForEntry — live screen ready (autoplay disabled)")
    }

    @discardableResult
    func toggleFavorite(_ stream: LiveStream) -> Bool {
        let isFavoriteNow = AppSettingsStore.toggleFavoriteLiveStream(stream.streamId)

        if selectedCategoryId == Self.favoritesCategoryId {
            let favoriteIds = AppSettingsStore.favoriteLiveStreamIDs
            streams = ParentalControl.shared.filterLiveStreams(
                allStreamsCache.filter { favoriteIds.contains($0.streamId) }
            )
            if let selected = selectedStream,
               !favoriteIds.contains(selected.streamId) {
                applySelectedStream(streams.first)
            }
        }

        return isFavoriteNow
    }

    func loadCategories() async {
        if useSimplifiedLiveLoading {
            await loadCategoriesSimplified()
            return
        }

        syncSessionContextIfNeeded()
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        let hiddenCategories = Set(AppSettingsStore.hiddenCategoryIDs(for: .live).map(normalizedCategoryID))

        if !categories.isEmpty, !allStreamsCache.isEmpty {
            AppLogger.liveTV.info("loadCategories — using in-memory cache (categories=\(self.categories.count) streams=\(self.allStreamsCache.count))")
            resolveSelectedCategory(allStreams: allStreamsCache)
            if streams.isEmpty {
                await loadStreams(prefetchedAllStreams: allStreamsCache, updateLoading: false)
            }
            return
        }

        AppLogger.liveTV.info("loadCategories — starting (memory empty, fetching disk cache + network)")
        let hasCachedContent = await hydrateFromDiskCache(hiddenCategoryIds: hiddenCategories)
        AppLogger.liveTV.info("loadCategories — disk cache: hasCachedContent=\(hasCachedContent) categories=\(self.categories.count) streams=\(self.allStreamsCache.count)")

        // Parallel network fetch: categories + full stream list.
        async let fetchedCategories = requestWithTimeout(Self.categoriesRequestTimeout) {
            try await APIClient.shared.getLiveCategories()
        }
        async let fetchedStreams = requestWithTimeout(Self.streamsRequestTimeout) {
            try await APIClient.shared.getLiveStreams(categoryId: nil)
        }

        let categoriesResult: Result<[LiveCategory], Error>
        do {
            categoriesResult = .success(try await fetchedCategories)
        } catch {
            AppLogger.liveTV.error("loadCategories — categories fetch failed: \(error.localizedDescription, privacy: .public)")
            categoriesResult = .failure(error)
        }

        var latestBaseCategories: [LiveCategory]?
        if case .success(let fetchedCategories) = categoriesResult {
            updateCategoryNameMap(with: fetchedCategories)
            let filtered = filteredCategories(fetchedCategories, hiddenCategoryIds: hiddenCategories)
            AppLogger.liveTV.info("loadCategories — categories fetched: raw=\(fetchedCategories.count) filtered=\(filtered.count)")
            if !filtered.isEmpty {
                latestBaseCategories = filtered
                // Show categories immediately while streams are still loading.
                categories = withVirtualCategories(filtered)
                persistCategoriesToDisk(filtered)
            }
        }

        let streamsResult: Result<[LiveStream], Error>
        do {
            streamsResult = .success(try await fetchedStreams)
        } catch {
            AppLogger.liveTV.error("loadCategories — streams fetch failed: \(error.localizedDescription, privacy: .public)")
            streamsResult = .failure(error)
        }

        var latestStreams: [LiveStream]?
        if case .success(let fetchedStreams) = streamsResult {
            AppLogger.liveTV.info("loadCategories — streams fetched: count=\(fetchedStreams.count)")
            latestStreams = fetchedStreams
            allStreamsCache = fetchedStreams
            persistStreamsToDisk(fetchedStreams)
        }

        if latestBaseCategories == nil, let latestStreams, !latestStreams.isEmpty {
            let derived = buildCategoriesFromStreams(latestStreams, hiddenCategoryIds: hiddenCategories)
            AppLogger.liveTV.info("loadCategories — derived categories from streams: count=\(derived.count)")
            latestBaseCategories = derived
            categories = withVirtualCategories(derived)
            persistCategoriesToDisk(derived)
        }

        if let streamsForSelection = latestStreams ?? (!allStreamsCache.isEmpty ? allStreamsCache : nil) {
            resolveSelectedCategory(allStreams: streamsForSelection)
            await loadStreams(prefetchedAllStreams: streamsForSelection, updateLoading: false)
            errorMessage = nil
            return
        }

        // Stale-while-revalidate fallback: keep showing cached data if refresh failed.
        if hasCachedContent {
            AppLogger.liveTV.warning("loadCategories — network failed, keeping stale cache")
            return
        }

        if case .failure(let streamError) = streamsResult {
            AppLogger.liveTV.error("loadCategories — fatal: no streams and no cache — \(streamError.localizedDescription, privacy: .public)")
            errorMessage = streamError.localizedDescription
        } else if case .failure(let categoryError) = categoriesResult {
            AppLogger.liveTV.error("loadCategories — fatal: no categories and no cache — \(categoryError.localizedDescription, privacy: .public)")
            errorMessage = categoryError.localizedDescription
        }
    }

    func loadStreams(prefetchedAllStreams: [LiveStream]? = nil, updateLoading: Bool = true) async {
        if useSimplifiedLiveLoading {
            await loadStreamsSimplified(prefetchedAllStreams: prefetchedAllStreams, updateLoading: updateLoading)
            return
        }

        syncSessionContextIfNeeded()
        if updateLoading {
            isLoading = true
        }
        defer {
            if updateLoading {
                isLoading = false
            }
        }

        do {
            if selectedCategoryId == nil {
                let allStreams = try await loadAllStreams(prefetchedAllStreams: prefetchedAllStreams)
                resolveSelectedCategory(allStreams: allStreams)
            }

            guard let currentCategoryId = selectedCategoryId else {
                if !allStreamsCache.isEmpty {
                    selectedCategoryId = Self.allCategoryId
                    persistSelectedCategoryId(Self.allCategoryId)
                    streams = allStreamsCache
                } else {
                    streams = []
                    applySelectedStream(nil)
                    epg = []
                }
                return
            }

            persistSelectedCategoryId(currentCategoryId)
            let allStreams = try await loadAllStreams(prefetchedAllStreams: prefetchedAllStreams)
            var loadedStreams: [LiveStream] = []

            switch currentCategoryId {
            case Self.allCategoryId:
                loadedStreams = allStreams
                AppLogger.liveTV.info("loadStreams — category=ALL count=\(loadedStreams.count)")

            case Self.favoritesCategoryId:
                let favoriteIds = AppSettingsStore.favoriteLiveStreamIDs
                loadedStreams = allStreams.filter { favoriteIds.contains($0.streamId) }
                AppLogger.liveTV.info("loadStreams — category=FAVORITES count=\(loadedStreams.count)")

            case Self.recentsCategoryId:
                let streamById = Dictionary(uniqueKeysWithValues: allStreams.map { ($0.streamId, $0) })
                let recentIds = AppSettingsStore.channelHistory().map(\.streamId)
                loadedStreams = recentIds.compactMap { streamById[$0] }
                AppLogger.liveTV.info("loadStreams — category=RECENTS count=\(loadedStreams.count)")

            default:
                let localFiltered = allStreams.filter { streamMatchesCategory($0, currentCategoryId) }
                if !localFiltered.isEmpty {
                    loadedStreams = localFiltered
                    AppLogger.liveTV.info("loadStreams — category=\(currentCategoryId, privacy: .public) matched locally count=\(localFiltered.count)")
                } else {
                    // Compatibility fallback: some providers ignore/misreport category IDs in full list.
                    AppLogger.liveTV.warning("loadStreams — category=\(currentCategoryId, privacy: .public) no local match in \(allStreams.count) streams, falling back to category-specific API call")
                    loadedStreams = try await requestWithTimeout(Self.categoryStreamsRequestTimeout) {
                        try await APIClient.shared.getLiveStreams(categoryId: currentCategoryId)
                    }
                    AppLogger.liveTV.info("loadStreams — category=\(currentCategoryId, privacy: .public) API fallback count=\(loadedStreams.count)")
                }
            }

            loadedStreams = ParentalControl.shared.filterLiveStreams(loadedStreams)
            streams = loadedStreams
            ensureAllCategoryFallbackAfterLoad()

            if let selected = selectedStream,
               let refreshedSelection = streams.first(where: { $0.streamId == selected.streamId }) {
                applySelectedStream(refreshedSelection)
                AppLogger.liveTV.debug("loadStreams — keeping selected stream id=\(refreshedSelection.streamId)")
            } else if let autoSelected = launchAutoSelectedStream(in: streams) {
                AppLogger.liveTV.info("launchAutomation — auto-selecting stream id=\(autoSelected.streamId) name=\(autoSelected.name, privacy: .public)")
                selectStream(autoSelected)
            } else {
                if selectedStream != nil {
                    AppLogger.liveTV.info("loadStreams — selected stream unavailable after reload, clearing selection")
                } else {
                    AppLogger.liveTV.info("loadStreams — autoplay disabled, waiting explicit stream selection")
                }
                clearSelectedStream()
            }

            if streams.isEmpty {
                AppLogger.liveTV.info("loadStreams — empty stream list for selected category")
                epg = []
            }
        } catch {
            AppLogger.liveTV.error("loadStreams — failed for category=\(self.selectedCategoryId ?? "nil", privacy: .public) error=\(error.localizedDescription, privacy: .public)")
            ensureAllCategoryFallbackAfterLoad()
            errorMessage = error.localizedDescription
        }
    }

    func selectStream(_ stream: LiveStream) {
        if ParentalControl.shared.isActive,
           ParentalControl.shared.isAdultContent(name: stream.name, categoryName: stream.categoryName) {
            AppLogger.liveTV.info("selectStream — blocked by parental control id=\(stream.streamId)")
            return
        }

        let previousStreamId = selectedStream?.streamId
        let didChangeStream = previousStreamId != stream.streamId

        epgTask?.cancel()
        applySelectedStream(stream)
        epg = []
        isEpgLoading = true
        streamError = nil
        if didChangeStream {
            streamReloadToken = UUID()
        }
        streamPlayToken = UUID()
        AppSettingsStore.recordChannelHistory(streamId: stream.streamId, name: stream.name)
        AppLogger.liveTV.info("selectStream — explicit selection starting playback id=\(stream.streamId) name=\(stream.name, privacy: .public)")

        guard isEpgEnabled else {
            isEpgLoading = false
            AppLogger.liveTV.debug("selectStream — EPG disabled")
            return
        }

        let selectedStreamId = stream.streamId
        epgTask = Task {
            do {
                // Race EPG load against an 8-second timeout — never blocks UI/navigation.
                let loadedEpg: [EpgProgramme] = try await withThrowingTaskGroup(of: [EpgProgramme].self) { group in
                    group.addTask { try await self.epgLoader(selectedStreamId, 8) }
                    group.addTask {
                        try await Task.sleep(nanoseconds: 8_000_000_000)
                        return [] // Timeout: treat as empty EPG, not an error
                    }
                    let result = try await group.next() ?? []
                    group.cancelAll()
                    return result
                }
                guard !Task.isCancelled else { return }
                guard selectedStream?.streamId == selectedStreamId else { return }
                epg = loadedEpg
                isEpgLoading = false
                AppLogger.liveTV.debug("EPG loaded — id=\(selectedStreamId) count=\(self.epg.count)")
            } catch {
                guard !Task.isCancelled else { return }
                guard selectedStream?.streamId == selectedStreamId else { return }
                AppLogger.liveTV.warning("EPG failed — id=\(selectedStreamId) error=\(error.localizedDescription, privacy: .public)")
                epg = []
                isEpgLoading = false
            }
        }
    }

    func resumeSelectedStreamPlayback() {
        guard selectedStream != nil else { return }
        streamPlayToken = UUID()
    }

    func retryCurrentStream() {
        streamError = nil
        streamReloadToken = UUID()
    }

    func clearSelectedStream() {
        epgTask?.cancel()
        epgTask = nil
        applySelectedStream(nil)
        epg = []
        streamError = nil
    }

    private func loadCategoriesSimplified() async {
        syncSessionContextIfNeeded()
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        let hiddenCategories = Set(AppSettingsStore.hiddenCategoryIDs(for: .live).map(normalizedCategoryID))

        do {
            async let fetchedCategoriesTask = requestWithTimeout(Self.categoriesRequestTimeout) {
                try await APIClient.shared.getLiveCategories()
            }
            let fetchedStreams = try await requestWithTimeout(Self.streamsRequestTimeout) {
                try await APIClient.shared.getLiveStreams(categoryId: nil)
            }

            allStreamsCache = fetchedStreams
            persistStreamsToDisk(fetchedStreams)

            let fetchedCategories = (try? await fetchedCategoriesTask) ?? []
            if !fetchedCategories.isEmpty {
                updateCategoryNameMap(with: fetchedCategories)
            }

            let baseCategoriesFromAPI = filteredCategories(fetchedCategories, hiddenCategoryIds: hiddenCategories)
            let baseCategories: [LiveCategory]
            if !baseCategoriesFromAPI.isEmpty {
                baseCategories = baseCategoriesFromAPI
            } else {
                baseCategories = buildCategoriesFromStreams(
                    fetchedStreams,
                    hiddenCategoryIds: hiddenCategories
                )
            }
            categories = withVirtualCategories(baseCategories)
            persistCategoriesToDisk(baseCategories)
            resolveSelectedCategory(allStreams: fetchedStreams)

            await loadStreamsSimplified(prefetchedAllStreams: fetchedStreams, updateLoading: false)
            errorMessage = nil
            AppLogger.liveTV.info("loadCategoriesSimplified — streams=\(fetchedStreams.count) categories=\(baseCategories.count)")
        } catch {
            AppLogger.liveTV.error("loadCategoriesSimplified — failed: \(error.localizedDescription, privacy: .public)")
            errorMessage = error.localizedDescription
        }
    }

    private func loadStreamsSimplified(
        prefetchedAllStreams: [LiveStream]? = nil,
        updateLoading: Bool = true
    ) async {
        syncSessionContextIfNeeded()
        if updateLoading {
            isLoading = true
        }
        defer {
            if updateLoading {
                isLoading = false
            }
        }

        do {
            let allStreams: [LiveStream]
            if let prefetchedAllStreams {
                allStreams = prefetchedAllStreams
                allStreamsCache = prefetchedAllStreams
            } else if !allStreamsCache.isEmpty {
                allStreams = allStreamsCache
            } else {
                let fetched = try await requestWithTimeout(Self.streamsRequestTimeout) {
                    try await APIClient.shared.getLiveStreams(categoryId: nil)
                }
                allStreams = fetched
                allStreamsCache = fetched
                persistStreamsToDisk(fetched)
            }

            if categories.isEmpty {
                let hiddenCategories = Set(AppSettingsStore.hiddenCategoryIDs(for: .live).map(normalizedCategoryID))
                let baseCategories = buildCategoriesFromStreams(allStreams, hiddenCategoryIds: hiddenCategories)
                updateCategoryNameMap(with: baseCategories)
                categories = withVirtualCategories(baseCategories)
                persistCategoriesToDisk(baseCategories)
            }

            let categoryId = selectedCategoryId ?? Self.allCategoryId
            selectedCategoryId = categoryId
            persistSelectedCategoryId(categoryId)

            var loadedStreams: [LiveStream]
            switch categoryId {
            case Self.allCategoryId:
                loadedStreams = allStreams
            case Self.favoritesCategoryId:
                let favoriteIds = AppSettingsStore.favoriteLiveStreamIDs
                loadedStreams = allStreams.filter { favoriteIds.contains($0.streamId) }
            case Self.recentsCategoryId:
                let streamById = Dictionary(uniqueKeysWithValues: allStreams.map { ($0.streamId, $0) })
                let recentIds = AppSettingsStore.channelHistory().map(\.streamId)
                loadedStreams = recentIds.compactMap { streamById[$0] }
            default:
                loadedStreams = allStreams.filter { streamMatchesCategory($0, categoryId) }
            }

            if loadedStreams.isEmpty, categoryId != Self.allCategoryId {
                selectedCategoryId = Self.allCategoryId
                persistSelectedCategoryId(Self.allCategoryId)
                loadedStreams = allStreams
            }

            loadedStreams = ParentalControl.shared.filterLiveStreams(loadedStreams)
            streams = loadedStreams
            if let selected = selectedStream,
               let refreshedSelection = streams.first(where: { $0.streamId == selected.streamId }) {
                applySelectedStream(refreshedSelection)
            } else {
                clearSelectedStream()
            }

            if streams.isEmpty {
                epg = []
            }

            errorMessage = nil
            AppLogger.liveTV.info("loadStreamsSimplified — category=\(self.selectedCategoryId ?? "nil", privacy: .public) count=\(loadedStreams.count)")
        } catch {
            AppLogger.liveTV.error("loadStreamsSimplified — failed: \(error.localizedDescription, privacy: .public)")
            errorMessage = error.localizedDescription
        }
    }

    private func loadAllStreams(prefetchedAllStreams: [LiveStream]? = nil) async throws -> [LiveStream] {
        if let prefetchedAllStreams {
            allStreamsCache = prefetchedAllStreams
            return prefetchedAllStreams
        }

        if !allStreamsCache.isEmpty {
            return allStreamsCache
        }

        if let freshCached = loadStreamsFromDisk(includeStale: false), !freshCached.isEmpty {
            allStreamsCache = freshCached
            return freshCached
        }

        let staleCached = loadStreamsFromDisk(includeStale: true)
        do {
            let fetched = try await requestWithTimeout(Self.streamsRequestTimeout) {
                try await APIClient.shared.getLiveStreams(categoryId: nil)
            }
            allStreamsCache = fetched
            persistStreamsToDisk(fetched)
            return fetched
        } catch {
            if let staleCached, !staleCached.isEmpty {
                allStreamsCache = staleCached
                return staleCached
            }
            throw error
        }
    }

    private func ensureAllCategoryFallbackAfterLoad() {
        guard selectedCategoryId != Self.allCategoryId else { return }
        let hasSearchTerm = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard streams.isEmpty || (!hasSearchTerm && filteredStreams.isEmpty) else { return }
        guard !allStreamsCache.isEmpty else { return }

        if let fallbackCategoryId = firstCategoryWithStreams(in: categories, allStreams: allStreamsCache)
            ?? categories.first(where: { !Self.isVirtualCategory($0.id) })?.id {
            selectedCategoryId = fallbackCategoryId
            persistSelectedCategoryId(fallbackCategoryId)
            let fallbackStreams = allStreamsCache.filter { streamMatchesCategory($0, fallbackCategoryId) }
            if !fallbackStreams.isEmpty {
                streams = fallbackStreams
                return
            }
        }

        selectedCategoryId = Self.allCategoryId
        persistSelectedCategoryId(Self.allCategoryId)
        streams = allStreamsCache
    }

    private func hydrateFromDiskCache(hiddenCategoryIds: Set<String>) async -> Bool {
        var hasCachedContent = false

        if let cachedStreams = loadStreamsFromDisk(includeStale: true), !cachedStreams.isEmpty {
            allStreamsCache = cachedStreams
            hasCachedContent = true
        }

        if let cachedCategories = loadCategoriesFromDisk(includeStale: true) {
            let filtered = filteredCategories(cachedCategories, hiddenCategoryIds: hiddenCategoryIds)
            if !filtered.isEmpty {
                updateCategoryNameMap(with: filtered)
                categories = withVirtualCategories(filtered)
                hasCachedContent = true
            }
        }

        if categories.isEmpty, !allStreamsCache.isEmpty {
            categories = withVirtualCategories(
                buildCategoriesFromStreams(allStreamsCache, hiddenCategoryIds: hiddenCategoryIds)
            )
            hasCachedContent = true
        }

        if hasCachedContent, !allStreamsCache.isEmpty {
            resolveSelectedCategory(allStreams: allStreamsCache)
            await loadStreams(prefetchedAllStreams: allStreamsCache, updateLoading: false)
        }

        return hasCachedContent
    }

    private func resolveSelectedCategory(allStreams: [LiveStream]) {
        guard !categories.isEmpty else {
            AppLogger.liveTV.warning("resolveSelectedCategory — no categories available")
            selectedCategoryId = nil
            persistSelectedCategoryId(nil)
            return
        }

        let availableIds = Set(categories.map(\.id))
        let persistedSelection = loadPersistedSelectedCategoryId()
            .flatMap { availableIds.contains($0) ? $0 : nil }
        let currentSelection = selectedCategoryId
            .flatMap { availableIds.contains($0) ? $0 : nil }

        if let candidate = persistedSelection ?? currentSelection,
           !Self.isVirtualCategory(candidate),
           allStreams.contains(where: { streamMatchesCategory($0, candidate) }) {
                AppLogger.liveTV.debug("resolveSelectedCategory — restored to \(candidate, privacy: .public)")
                selectedCategoryId = candidate
                persistSelectedCategoryId(candidate)
                return
        }

        let resolved = firstCategoryWithStreams(in: categories, allStreams: allStreams)
            ?? categories.first(where: { !Self.isVirtualCategory($0.id) })?.id
            ?? (availableIds.contains(Self.allCategoryId) ? Self.allCategoryId : categories.first?.id)
        AppLogger.liveTV.info("resolveSelectedCategory — selected=\(resolved ?? "nil", privacy: .public) (persisted=\(persistedSelection ?? "nil", privacy: .public) current=\(currentSelection ?? "nil", privacy: .public))")
        selectedCategoryId = resolved
        persistSelectedCategoryId(selectedCategoryId)
    }

    private func withVirtualCategories(_ baseCategories: [LiveCategory]) -> [LiveCategory] {
        var output = baseCategories.filter { !Self.isVirtualCategory($0.id) }
        let allCategory = LiveCategory(categoryId: Self.allCategoryId, categoryName: String(localized: "live.all"))
        let favoritesCategory = LiveCategory(categoryId: Self.favoritesCategoryId, categoryName: String(localized: "live.favorites"))
        let recentsCategory = LiveCategory(categoryId: Self.recentsCategoryId, categoryName: String(localized: "live.recents"))
        output.insert(recentsCategory, at: 0)
        output.insert(favoritesCategory, at: 0)
        output.insert(allCategory, at: 0)
        return output
    }

    private func filteredCategories(_ source: [LiveCategory], hiddenCategoryIds: Set<String>) -> [LiveCategory] {
        let withoutAdult = ParentalControl.shared.filterLiveCategories(source)
        guard !hiddenCategoryIds.isEmpty else { return withoutAdult }
        return withoutAdult.filter { !hiddenCategoryIds.contains(normalizedCategoryID($0.id)) }
    }

    private func syncSessionContextIfNeeded() {
        if !didCleanupLegacyCacheKeys {
            removeLegacyCacheKeys()
            didCleanupLegacyCacheKeys = true
        }

        let newFingerprint = resolvedSessionFingerprint()
        if activeSessionFingerprint == nil {
            activeSessionFingerprint = newFingerprint
            return
        }

        guard activeSessionFingerprint != newFingerprint else { return }
        let previousFingerprint = activeSessionFingerprint ?? "anonymous"
        AppLogger.liveTV.info("session changed - old=\(previousFingerprint, privacy: .public) new=\(newFingerprint, privacy: .public)")
        removeCacheNamespace(for: previousFingerprint)
        activeSessionFingerprint = newFingerprint
        epgTask?.cancel()
        epgTask = nil
        didPerformLaunchAutoSelection = false
        allStreamsCache = []
        categoryNameById = [:]
        categories = []
        streams = []
        selectedCategoryId = nil
        selectedStreamPlaybackURLs = []
        selectedStream = nil
        epg = []
        streamError = nil
        errorMessage = nil
    }

    private func resolvedSessionFingerprint() -> String {
        let fingerprint = APIClient.shared.sessionFingerprint.trimmingCharacters(in: .whitespacesAndNewlines)
        return fingerprint.isEmpty ? "anonymous" : fingerprint
    }

    private func namespacedKey(prefix: String, sessionFingerprint: String? = nil) -> String {
        let fingerprint = (sessionFingerprint ?? activeSessionFingerprint ?? resolvedSessionFingerprint())
        return "\(prefix)_\(fingerprint)"
    }

    private func streamsCacheKey() -> String {
        namespacedKey(prefix: Self.streamsCacheKeyPrefix)
    }

    private func streamsCacheTimestampKey() -> String {
        namespacedKey(prefix: Self.streamsCacheTimestampKeyPrefix)
    }

    private func categoriesCacheKey() -> String {
        namespacedKey(prefix: Self.categoriesCacheKeyPrefix)
    }

    private func categoriesCacheTimestampKey() -> String {
        namespacedKey(prefix: Self.categoriesCacheTimestampKeyPrefix)
    }

    private func selectedCategoryKey() -> String {
        namespacedKey(prefix: Self.selectedCategoryKeyPrefix)
    }

    private func removeLegacyCacheKeys() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: Self.legacyStreamsCacheKey)
        defaults.removeObject(forKey: Self.legacyStreamsCacheTimestampKey)
        defaults.removeObject(forKey: Self.legacyCategoriesCacheKey)
        defaults.removeObject(forKey: Self.legacyCategoriesCacheTimestampKey)
        defaults.removeObject(forKey: Self.legacySelectedCategoryKey)
    }

    private func clearPersistedLiveCaches() {
        let defaults = UserDefaults.standard
        let liveCachePrefixes = [
            Self.streamsCacheKeyPrefix,
            Self.streamsCacheTimestampKeyPrefix,
            Self.categoriesCacheKeyPrefix,
            Self.categoriesCacheTimestampKeyPrefix,
            Self.selectedCategoryKeyPrefix
        ]
        for key in defaults.dictionaryRepresentation().keys {
            if liveCachePrefixes.contains(where: { key.hasPrefix($0) }) {
                defaults.removeObject(forKey: key)
            }
        }
        removeLegacyCacheKeys()
    }

    private func removeCacheNamespace(for sessionFingerprint: String) {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: namespacedKey(prefix: Self.streamsCacheKeyPrefix, sessionFingerprint: sessionFingerprint))
        defaults.removeObject(forKey: namespacedKey(prefix: Self.streamsCacheTimestampKeyPrefix, sessionFingerprint: sessionFingerprint))
        defaults.removeObject(forKey: namespacedKey(prefix: Self.categoriesCacheKeyPrefix, sessionFingerprint: sessionFingerprint))
        defaults.removeObject(forKey: namespacedKey(prefix: Self.categoriesCacheTimestampKeyPrefix, sessionFingerprint: sessionFingerprint))
        defaults.removeObject(forKey: namespacedKey(prefix: Self.selectedCategoryKeyPrefix, sessionFingerprint: sessionFingerprint))
    }

    private func persistStreamsToDisk(_ streams: [LiveStream]) {
        let payload = streams.map(CachedLiveStream.init)
        guard let data = try? JSONEncoder().encode(payload) else { return }
        let defaults = UserDefaults.standard
        defaults.set(data, forKey: streamsCacheKey())
        defaults.set(Date().timeIntervalSince1970, forKey: streamsCacheTimestampKey())
    }

    private func loadStreamsFromDisk(includeStale: Bool) -> [LiveStream]? {
        let defaults = UserDefaults.standard
        guard let data = defaults.data(forKey: streamsCacheKey()),
              let payload = try? JSONDecoder().decode([CachedLiveStream].self, from: data) else {
            return nil
        }

        let timestamp = defaults.double(forKey: streamsCacheTimestampKey())
        let age = Date().timeIntervalSince1970 - timestamp
        let isFresh = timestamp > 0 && age <= Self.streamsCacheTTL
        guard includeStale || isFresh else { return nil }
        return payload.map(\.model)
    }

    private func persistCategoriesToDisk(_ categories: [LiveCategory]) {
        let baseCategories = categories.filter { !Self.isVirtualCategory($0.id) }
        let payload = baseCategories.map(CachedLiveCategory.init)
        guard let data = try? JSONEncoder().encode(payload) else { return }
        let defaults = UserDefaults.standard
        defaults.set(data, forKey: categoriesCacheKey())
        defaults.set(Date().timeIntervalSince1970, forKey: categoriesCacheTimestampKey())
    }

    private func loadCategoriesFromDisk(includeStale: Bool) -> [LiveCategory]? {
        let defaults = UserDefaults.standard
        guard let data = defaults.data(forKey: categoriesCacheKey()),
              let payload = try? JSONDecoder().decode([CachedLiveCategory].self, from: data) else {
            return nil
        }

        let timestamp = defaults.double(forKey: categoriesCacheTimestampKey())
        let age = Date().timeIntervalSince1970 - timestamp
        let isFresh = timestamp > 0 && age <= Self.categoriesCacheTTL
        guard includeStale || isFresh else { return nil }
        return payload.map(\.model)
    }

    private func persistSelectedCategoryId(_ id: String?) {
        let defaults = UserDefaults.standard
        guard let id else {
            defaults.removeObject(forKey: selectedCategoryKey())
            return
        }
        defaults.set(id, forKey: selectedCategoryKey())
    }

    private func loadPersistedSelectedCategoryId() -> String? {
        let value = UserDefaults.standard.string(forKey: selectedCategoryKey())?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    private func requestWithTimeout<T>(
        _ seconds: TimeInterval,
        operation: @escaping () async throws -> T
    ) async throws -> T {
        let timeoutNanos = UInt64(max(1, seconds) * 1_000_000_000)
        return try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask {
                try await operation()
            }
            group.addTask {
                try await Task.sleep(nanoseconds: timeoutNanos)
                AppLogger.liveTV.warning("requestWithTimeout — timed out after \(seconds)s")
                throw URLError(.timedOut)
            }
            guard let first = try await group.next() else {
                throw URLError(.unknown)
            }
            group.cancelAll()
            return first
        }
    }

    private static func isVirtualCategory(_ id: String) -> Bool {
        id == Self.allCategoryId || id == Self.favoritesCategoryId || id == Self.recentsCategoryId
    }

    private func firstCategoryWithStreams(in categories: [LiveCategory], allStreams: [LiveStream]) -> String? {
        for category in categories where !Self.isVirtualCategory(category.id) {
            if allStreams.contains(where: { streamMatchesCategory($0, category.id) }) {
                return category.id
            }
        }
        return nil
    }

    private func buildCategoriesFromStreams(_ streams: [LiveStream], hiddenCategoryIds: Set<String>) -> [LiveCategory] {
        let parental = ParentalControl.shared
        let parentalActive = parental.isActive
        let normalizedHiddenIds = Set(hiddenCategoryIds.map(normalizedCategoryID))
        var seenIds = Set<String>()
        var output: [LiveCategory] = []

        for stream in streams {
            if parentalActive,
               parental.isAdultContent(name: stream.name, categoryName: stream.categoryName) {
                continue
            }

            let ids = (stream.categoryIds ?? []).map {
                normalizedCategoryID($0)
            }.filter { !$0.isEmpty }

            if ids.isEmpty,
               let categoryName = stream.categoryName?.trimmingCharacters(in: .whitespacesAndNewlines),
               !categoryName.isEmpty {
                if parentalActive, parental.isAdultCategory(name: categoryName) {
                    continue
                }
                let syntheticId = syntheticCategoryID(for: categoryName)
                if !normalizedHiddenIds.contains(syntheticId) && !seenIds.contains(syntheticId) {
                    seenIds.insert(syntheticId)
                    output.append(LiveCategory(categoryId: syntheticId, categoryName: categoryName))
                }
            }

            for id in ids {
                if normalizedHiddenIds.contains(id) || seenIds.contains(id) { continue }
                seenIds.insert(id)

                let normalizedName = stream.categoryName?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let displayName: String
                if let mappedName = preferredCategoryName(for: id, fallbackName: normalizedName) {
                    if parentalActive, parental.isAdultCategory(name: mappedName) {
                        continue
                    }
                    displayName = mappedName
                } else {
                    displayName = "Categoria"
                }

                output.append(LiveCategory(categoryId: id, categoryName: displayName))
            }
        }

        return output.sorted { $0.categoryName.localizedCaseInsensitiveCompare($1.categoryName) == .orderedAscending }
    }

    private func streamMatchesCategory(_ stream: LiveStream, _ categoryId: String) -> Bool {
        let normalizedCategory = normalizedCategoryID(categoryId)
        guard !normalizedCategory.isEmpty else { return false }
        let streamCategoryIds = (stream.categoryIds ?? []).map {
            normalizedCategoryID($0)
        }
        if streamCategoryIds.contains(normalizedCategory) {
            return true
        }

        if normalizedCategory.hasPrefix(Self.namedCategoryPrefix),
           let streamCategoryName = stream.categoryName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !streamCategoryName.isEmpty {
            return syntheticCategoryID(for: streamCategoryName) == normalizedCategory
        }

        guard let selectedCategory = categories.first(where: { normalizedCategoryID($0.id) == normalizedCategory }),
              let selectedCategoryName = normalizedCategoryName(selectedCategory.categoryName),
              let streamCategoryName = normalizedCategoryName(stream.categoryName) else {
            return false
        }
        return selectedCategoryName == streamCategoryName
    }

    private func updateCategoryNameMap(with categories: [LiveCategory]) {
        for category in categories where !Self.isVirtualCategory(category.id) {
            let id = normalizedCategoryID(category.id)
            let name = category.categoryName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, !name.isEmpty, !isLikelyNumericCategoryName(name) else { continue }
            categoryNameById[id] = name
        }
    }

    private func preferredCategoryName(for id: String, fallbackName: String?) -> String? {
        if let mapped = categoryNameById[normalizedCategoryID(id)],
           !mapped.isEmpty {
            return mapped
        }

        guard let fallbackName else { return nil }
        let trimmed = fallbackName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isLikelyNumericCategoryName(trimmed) else { return nil }
        return trimmed
    }

    private func isLikelyNumericCategoryName(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        return Int(trimmed) != nil
    }

    private func normalizedCategoryID(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if let asInt = Int(trimmed) {
            return String(asInt)
        }
        return trimmed
    }

    private func launchAutoSelectedStream(in streams: [LiveStream]) -> LiveStream? {
        guard !didPerformLaunchAutoSelection else { return nil }
        guard selectedStream == nil else { return nil }

        if let streamIdValue = launchArgumentValue(named: "-debug_live_stream_id"),
           let streamId = Int(streamIdValue),
           let matching = streams.first(where: { $0.streamId == streamId }) {
            didPerformLaunchAutoSelection = true
            return matching
        }

        if ProcessInfo.processInfo.arguments.contains("-debug_live_autoselect_first"),
           let first = streams.first {
            didPerformLaunchAutoSelection = true
            return first
        }

        return nil
    }

    private func launchArgumentValue(named name: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else {
            return nil
        }
        let value = arguments[index + 1].trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    private func normalizedCategoryName(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let normalized = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        return normalized.isEmpty ? nil : normalized
    }

    private func syntheticCategoryID(for categoryName: String) -> String {
        let normalized = categoryName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        return "\(Self.namedCategoryPrefix)\(normalized)"
    }

    private func applySelectedStream(_ stream: LiveStream?) {
        selectedStream = stream
        let newURLs = stream.map(makePlaybackURLs(for:)) ?? []
        if newURLs.map(\.absoluteString) != selectedStreamPlaybackURLs.map(\.absoluteString) {
            selectedStreamPlaybackURLs = newURLs
        }
    }

    private func makePlaybackURLs(for stream: LiveStream) -> [URL] {
        if DemoCatalog.isDemoStreamId(stream.streamId),
           let sentinel = URL(string: "demo://live/\(stream.streamId)") {
            return [sentinel]
        }
        return StreamPlayer.livePlaybackURLs(
            streamId: stream.streamId,
            containerExtension: stream.containerExtension,
            directSource: stream.directSource
        )
    }

    func currentAndNextProgramme(referenceDate: Date = Date()) -> (current: EpgProgramme?, next: EpgProgramme?) {
        let ordered = epg.sorted {
            (resolvedDate(for: $0, endTime: false) ?? .distantFuture) < (resolvedDate(for: $1, endTime: false) ?? .distantFuture)
        }
        guard !ordered.isEmpty else { return (nil, nil) }

        if let activeIndex = ordered.firstIndex(where: { programme in
            guard let start = resolvedDate(for: programme, endTime: false) else { return false }
            let end = resolvedDate(for: programme, endTime: true) ?? start.addingTimeInterval(60 * 60)
            return referenceDate >= start && referenceDate < end
        }) {
            let current = ordered[activeIndex]
            let next = ordered.indices.contains(activeIndex + 1) ? ordered[activeIndex + 1] : nil
            return (current, next)
        }

        if let nextIndex = ordered.firstIndex(where: {
            guard let start = resolvedDate(for: $0, endTime: false) else { return false }
            return start > referenceDate
        }) {
            let next = ordered[nextIndex]
            return (nil, next)
        }

        return (ordered.last, nil)
    }

    func formattedProgrammeTimeRange(_ programme: EpgProgramme?) -> String? {
        guard let programme else { return nil }
        guard let start = resolvedDate(for: programme, endTime: false) else { return nil }
        let end = resolvedDate(for: programme, endTime: true)
        if let end {
            return "\(Self.epgOutputTimeFormatter.string(from: start)) - \(Self.epgOutputTimeFormatter.string(from: end))"
        }
        return Self.epgOutputTimeFormatter.string(from: start)
    }

    private func resolvedDate(for programme: EpgProgramme, endTime: Bool) -> Date? {
        if endTime {
            if let raw = programme.end, let parsed = parseEpgDate(raw) { return parsed }
            if let ts = programme.endTimestamp.flatMap(TimeInterval.init) {
                return Date(timeIntervalSince1970: ts)
            }
            return nil
        }

        if let raw = programme.start, let parsed = parseEpgDate(raw) { return parsed }
        if let ts = programme.startTimestamp.flatMap(TimeInterval.init) {
            return Date(timeIntervalSince1970: ts)
        }
        return nil
    }

    private func parseEpgDate(_ value: String) -> Date? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        for formatter in Self.epgInputFormatters {
            if let date = formatter.date(from: trimmed) {
                return date
            }
        }
        if let ts = TimeInterval(trimmed), ts > 0 {
            return Date(timeIntervalSince1970: ts)
        }
        return nil
    }

    private static let epgInputFormats = [
        "yyyy-MM-dd HH:mm:ss",
        "yyyy-MM-dd HH:mm",
        "yyyy-MM-dd HH:mm:ss Z",
        "yyyy-MM-dd HH:mm Z",
        "yyyy-MM-dd'T'HH:mm:ssZ",
        "yyyy-MM-dd'T'HH:mm:ss.SSSZ",
        "yyyyMMddHHmmss",
        "HH:mm:ss",
        "HH:mm"
    ]

    private static let epgInputFormatters: [DateFormatter] = epgInputFormats.map { format in
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = format
        return formatter
    }

    private static let epgOutputTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateFormat = "HH:mm"
        return formatter
    }()
}

extension LiveTVViewModel {
    func debugSyncSessionContextIfNeeded() {
        syncSessionContextIfNeeded()
    }

    func debugStreamsCacheKey() -> String {
        streamsCacheKey()
    }
}

private extension LiveStream {
    init(
        cachedNum: Int?,
        cachedName: String,
        cachedStreamType: String?,
        cachedStreamId: Int,
        cachedStreamIcon: String?,
        cachedEpgChannelId: String?,
        cachedAdded: String?,
        cachedCategoryIds: [String]?,
        cachedCategoryName: String?,
        cachedContainerExtension: String?,
        cachedDirectSource: String?
    ) {
        num = cachedNum
        name = cachedName
        streamType = cachedStreamType
        streamId = cachedStreamId
        streamIcon = cachedStreamIcon
        epgChannelId = cachedEpgChannelId
        added = cachedAdded
        categoryIds = cachedCategoryIds
        categoryName = cachedCategoryName
        containerExtension = cachedContainerExtension
        directSource = cachedDirectSource
    }
}
