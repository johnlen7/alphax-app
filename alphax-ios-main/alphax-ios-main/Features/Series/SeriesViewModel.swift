// AlphaX — Series ViewModel
// Series categories with virtual "Todos" + "Recentes", list, search

import Foundation
import Combine

@MainActor
final class SeriesViewModel: ObservableObject {
    @Published var categories: [SeriesCategory] = []
    @Published var seriesList: [SeriesInfo] = [] {
        didSet { recomputeFilteredSeries() }
    }
    @Published var allSeries: [SeriesInfo] = [] // cache for virtual categories
    @Published var selectedCategoryId: String?
    @Published var searchText: String = ""
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published private(set) var filteredSeries: [SeriesInfo] = []
    @Published var sortOrder: SortOrder = .name {
        didSet { recomputeFilteredSeries() }
    }

    private var categorySeriesCache: [String: [SeriesInfo]] = [:]
    private var prefetchTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    private var activeSessionFingerprint: String?

    private static let categoriesCacheKeyPrefix = "series_categories_cache_v1"
    private static let categoriesCacheTimestampKeyPrefix = "series_categories_cache_v1_timestamp"
    private static let allSeriesCacheKeyPrefix = "series_all_streams_cache_v1"
    private static let allSeriesCacheTimestampKeyPrefix = "series_all_streams_cache_v1_timestamp"
    private static let selectedCategoryKeyPrefix = "series_selected_category_id_v1"
    private static let categoriesCacheTTL: TimeInterval = 24 * 60 * 60
    private static let allSeriesCacheTTL: TimeInterval = 24 * 60 * 60

    private struct CachedSeriesCategory: Codable {
        let categoryId: String
        let categoryName: String

        init(_ category: SeriesCategory) {
            categoryId = category.id
            categoryName = category.categoryName
        }

        var model: SeriesCategory {
            SeriesCategory(categoryId: categoryId, categoryName: categoryName)
        }
    }

    private struct CachedSeriesInfo: Codable {
        let num: Int?
        let name: String
        let seriesId: String?
        let cover: String?
        let plot: String?
        let cast: String?
        let director: String?
        let genre: String?
        let releaseDate: String?
        let rating: String?
        let rating5based: Double?
        let categoryIds: [String]?
        let youtubeTrailer: String?

        init(_ series: SeriesInfo) {
            num = series.num
            name = series.name
            seriesId = series.seriesId
            cover = series.cover
            plot = series.plot
            cast = series.cast
            director = series.director
            genre = series.genre
            releaseDate = series.releaseDate
            rating = series.rating
            rating5based = series.rating5based
            categoryIds = series.categoryIds
            youtubeTrailer = series.youtubeTrailer
        }

        var model: SeriesInfo {
            SeriesInfo(
                num: num,
                name: name,
                seriesId: seriesId,
                cover: cover,
                plot: plot,
                cast: cast,
                director: director,
                genre: genre,
                releaseDate: releaseDate,
                rating: rating,
                rating5based: rating5based,
                categoryIds: categoryIds,
                youtubeTrailer: youtubeTrailer
            )
        }
    }
    
    static let allId = "__all__"
    static let recentId = "__recentes__"
    static let continueId = "__continue__"
    static let novidadesId = "__novidades__"
    
    enum SortOrder: String, CaseIterable {
        case name, rating, added

        var localizedLabel: String {
            switch self {
            case .name:   return String(localized: "movies.sort.name")
            case .rating: return String(localized: "movies.sort.rating")
            case .added:  return String(localized: "movies.sort.added")
            }
        }
    }

    var itemCount: Int { filteredSeries.count }

    init() {
        $searchText
            .removeDuplicates()
            .debounce(for: .milliseconds(200), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.recomputeFilteredSeries()
            }
            .store(in: &cancellables)
    }

    func resetCatalogCache(clearPersistedCache: Bool = false) {
        prefetchTask?.cancel()
        prefetchTask = nil
        categorySeriesCache.removeAll()
        categories = []
        seriesList = []
        allSeries = []
        selectedCategoryId = nil
        searchText = ""
        errorMessage = nil
        isLoading = false
        filteredSeries = []
        SeriesImageWarmupCache.reset()
        if clearPersistedCache {
            clearPersistedSeriesCaches()
        }
    }
    
    func loadCategories() async {
        syncSessionContextIfNeeded()
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        let hiddenCategories = Set(AppSettingsStore.hiddenCategoryIDs(for: .series).map(normalizedCategoryID))

        if !categories.isEmpty && (!allSeries.isEmpty || !categorySeriesCache.isEmpty) {
            resolvePreferredSelection()
            if seriesList.isEmpty {
                await loadSeries()
            }
            return
        }

        let hasCachedContent = hydrateFromDiskCache(hiddenCategoryIds: hiddenCategories)
        if hasCachedContent {
            resolvePreferredSelection()
            if seriesList.isEmpty {
                await loadSeries()
            }
            refreshCatalogInBackground(hiddenCategoryIds: hiddenCategories)
            return
        }

        await refreshCatalogFromNetwork(hiddenCategoryIds: hiddenCategories, updateErrorState: true)
    }
    
    func loadSeries() async {
        syncSessionContextIfNeeded()
        do {
            if selectedCategoryId == nil || !categories.contains(where: { $0.id == selectedCategoryId }) {
                resolvePreferredSelection()
            }

            guard let currentCategoryId = selectedCategoryId else {
                seriesList = []
                return
            }
            persistSelectedCategoryId(currentCategoryId)

            if currentCategoryId == Self.novidadesId {
                seriesList = await loadNovidadesSeries()
                return
            } else if currentCategoryId == Self.continueId {
                let items = PlaybackProgressStore.shared.localContinueItemsForSeries()
                seriesList = items.compactMap { item -> SeriesInfo? in
                    guard let contentId = item.content_id, !contentId.isEmpty else { return nil }
                    return SeriesInfo(
                        num: nil,
                        name: item.content_name ?? "",
                        seriesId: contentId,
                        cover: item.content_poster,
                        plot: nil,
                        cast: nil,
                        director: nil,
                        genre: nil,
                        releaseDate: nil,
                        rating: nil,
                        rating5based: nil,
                        categoryIds: nil,
                        youtubeTrailer: nil
                    )
                }
                return
            } else if currentCategoryId == Self.allId {
                let all = try await loadAllSeriesIfNeeded()
                seriesList = all
            } else if currentCategoryId == Self.recentId {
                let all = try await loadAllSeriesIfNeeded()
                seriesList = all.sorted { ($0.releaseDate ?? "") > ($1.releaseDate ?? "") }
            } else if let cached = categorySeriesCache[currentCategoryId] {
                seriesList = cached
            } else if !allSeries.isEmpty {
                let localFiltered = allSeries.filter { seriesMatchesCategory($0, categoryId: currentCategoryId) }
                if !localFiltered.isEmpty {
                    categorySeriesCache[currentCategoryId] = localFiltered
                    seriesList = localFiltered
                } else {
                    let fetched = try await APIClient.shared.getSeries(categoryId: currentCategoryId)
                    categorySeriesCache[currentCategoryId] = fetched
                    seriesList = fetched
                }
            } else {
                let fetched = try await APIClient.shared.getSeries(categoryId: currentCategoryId)
                categorySeriesCache[currentCategoryId] = fetched
                seriesList = fetched
            }

            if seriesList.isEmpty,
               currentCategoryId != Self.allId,
               currentCategoryId != Self.recentId,
               let fallbackCategoryId = firstNonVirtualCategoryWithContent(excluding: currentCategoryId) {
                selectedCategoryId = fallbackCategoryId
                if let cached = categorySeriesCache[fallbackCategoryId] {
                    seriesList = cached
                } else {
                    let fetched = try await APIClient.shared.getSeries(categoryId: fallbackCategoryId)
                    categorySeriesCache[fallbackCategoryId] = fetched
                    seriesList = fetched
                }
                persistSelectedCategoryId(selectedCategoryId)
            }

            prefetchCoverImages(from: seriesList.map(\.cover))
            prefetchAdjacentCategories(around: selectedCategoryId ?? currentCategoryId)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadNovidadesSeries() async -> [SeriesInfo] {
        let tracker = NewEpisodesTracker.shared

        // Background check for updates on tracked series
        if tracker.visitedCount > 0 {
            await tracker.checkForNewEpisodes(limit: 5)
        }

        // Series with detected new episodes
        let newSnapshots = tracker.snapshotsWithNewEpisodes()
        var items: [SeriesInfo] = newSnapshots.compactMap { snapshot in
            if let match = allSeries.first(where: { $0.seriesId == snapshot.seriesId }) {
                return match
            }
            return SeriesInfo(
                num: nil, name: snapshot.seriesName, seriesId: snapshot.seriesId,
                cover: snapshot.seriesPoster, plot: nil, cast: nil, director: nil,
                genre: nil, releaseDate: nil, rating: nil, rating5based: nil,
                categoryIds: nil, youtubeTrailer: nil
            )
        }

        // Smart fallback: if user has few tracked series, supplement with recent additions
        if items.count < 5 {
            let existingIds = Set(items.compactMap(\.seriesId))
            let all = (try? await loadAllSeriesIfNeeded()) ?? allSeries
            let recentAdditions = all
                .sorted { ($0.releaseDate ?? "") > ($1.releaseDate ?? "") }
                .filter { !existingIds.contains($0.seriesId ?? "") }

            if tracker.visitedCount < 3 {
                // Few tracked series — show more recent additions
                items.append(contentsOf: recentAdditions.prefix(20 - items.count))
            } else {
                // Has tracked series but few new episodes — show a few recent
                items.append(contentsOf: recentAdditions.prefix(10 - items.count))
            }
        }

        prefetchCoverImages(from: items.map(\.cover))
        return items
    }

    private func loadAllSeriesIfNeeded() async throws -> [SeriesInfo] {
        if !allSeries.isEmpty {
            return allSeries
        }

        if let freshCached = loadAllSeriesFromDisk(includeStale: false), !freshCached.isEmpty {
            allSeries = freshCached
            prefetchCoverImages(from: freshCached.map(\.cover))
            return freshCached
        }

        let staleCached = loadAllSeriesFromDisk(includeStale: true)
        do {
            let fetched = try await APIClient.shared.getSeries(categoryId: nil)
            allSeries = fetched
            persistAllSeriesToDisk(fetched)
            prefetchCoverImages(from: fetched.map(\.cover))
            return fetched
        } catch {
            if let staleCached, !staleCached.isEmpty {
                allSeries = staleCached
                prefetchCoverImages(from: staleCached.map(\.cover))
                return staleCached
            }
            throw error
        }
    }

    private func refreshCatalogInBackground(hiddenCategoryIds: Set<String>) {
        Task(priority: .utility) { [weak self] in
            guard let self else { return }
            await self.refreshCatalogFromNetwork(hiddenCategoryIds: hiddenCategoryIds, updateErrorState: false)
        }
    }

    private func refreshCatalogFromNetwork(
        hiddenCategoryIds: Set<String>,
        updateErrorState: Bool
    ) async {
        AppLogger.catalog.info("Series refreshCatalogFromNetwork — starting")
        do {
            var cats = try await APIClient.shared.getSeriesCategories()
            AppLogger.catalog.info("Series — fetched \(cats.count) series categories from API")
            if !hiddenCategoryIds.isEmpty {
                cats.removeAll { hiddenCategoryIds.contains(normalizedCategoryID($0.id)) }
            }
            if cats.isEmpty {
                AppLogger.catalog.warning("Series — categories empty after filtering, falling back to full stream fetch")
                let fetchedAllSeries = try await APIClient.shared.getSeries(categoryId: nil)
                AppLogger.catalog.info("Series — fetched \(fetchedAllSeries.count) items for category derivation")
                allSeries = fetchedAllSeries
                persistAllSeriesToDisk(fetchedAllSeries)
                cats = buildCategoriesFromSeries(fetchedAllSeries, hiddenCategoryIds: hiddenCategoryIds)
            }

            categories = withVirtualCategories(cats)
            persistCategoriesToDisk(cats)
            resolvePreferredSelection()
            await loadSeries()
            prefetchInitialCategories()
            errorMessage = nil
            AppLogger.catalog.info("Series refreshCatalogFromNetwork — done: \(self.categories.count) categories, \(self.seriesList.count) series displayed")
            Task(priority: .utility) { await NewEpisodesTracker.shared.checkForNewEpisodes() }
        } catch {
            AppLogger.catalog.error("Series — categories fetch failed: \(error.localizedDescription, privacy: .public), trying stream fallback")
            do {
                let fallbackItems = try await APIClient.shared.getSeries(categoryId: nil)
                AppLogger.catalog.info("Series — fallback fetched \(fallbackItems.count) items")
                allSeries = fallbackItems
                persistAllSeriesToDisk(fallbackItems)
                let cats = buildCategoriesFromSeries(fallbackItems, hiddenCategoryIds: hiddenCategoryIds)
                categories = withVirtualCategories(cats)
                persistCategoriesToDisk(cats)
                resolvePreferredSelection()
                await loadSeries()
                prefetchInitialCategories()
                errorMessage = nil
            } catch {
                AppLogger.catalog.error("Series — both category and stream fetch failed: \(error.localizedDescription, privacy: .public)")
                if updateErrorState || (categories.isEmpty && seriesList.isEmpty) {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func hydrateFromDiskCache(hiddenCategoryIds: Set<String>) -> Bool {
        var hasCachedContent = false

        if let cachedAllSeries = loadAllSeriesFromDisk(includeStale: true), !cachedAllSeries.isEmpty {
            allSeries = cachedAllSeries
            hasCachedContent = true
        }

        if let cachedCategories = loadCategoriesFromDisk(includeStale: true), !cachedCategories.isEmpty {
            let filtered = cachedCategories.filter { !hiddenCategoryIds.contains(normalizedCategoryID($0.id)) }
            if !filtered.isEmpty {
                categories = withVirtualCategories(filtered)
                hasCachedContent = true
            }
        }

        if categories.isEmpty, !allSeries.isEmpty {
            categories = withVirtualCategories(
                buildCategoriesFromSeries(allSeries, hiddenCategoryIds: hiddenCategoryIds)
            )
            hasCachedContent = true
        }

        if let persistedSelection = loadPersistedSelectedCategoryId(),
           categories.contains(where: { $0.id == persistedSelection }) {
            selectedCategoryId = persistedSelection
        }

        return hasCachedContent
    }

    private func withVirtualCategories(_ baseCategories: [SeriesCategory]) -> [SeriesCategory] {
        var output = baseCategories.filter { !Self.isVirtualCategory($0.id) }
        let todos = SeriesCategory(categoryId: Self.allId, categoryName: String(localized: "category.all"))
        let recentes = SeriesCategory(categoryId: Self.recentId, categoryName: String(localized: "category.recent"))
        let continuar = SeriesCategory(categoryId: Self.continueId, categoryName: String(localized: "continue_watching.title"))
        let novidades = SeriesCategory(categoryId: Self.novidadesId, categoryName: String(localized: "novidades.title"))
        output.insert(recentes, at: 0)
        output.insert(todos, at: 0)
        output.insert(novidades, at: 0)
        output.insert(continuar, at: 0)
        return output
    }

    private func seriesMatchesCategory(_ series: SeriesInfo, categoryId: String) -> Bool {
        let normalizedCategory = normalizedCategoryID(categoryId)
        guard !normalizedCategory.isEmpty else { return false }
        let ids = (series.categoryIds ?? []).map(normalizedCategoryID)
        return ids.contains(normalizedCategory)
    }

    private func prefetchInitialCategories() {
        guard !categories.isEmpty else { return }
        let ids = categories
            .map(\.id)
            .filter { !Self.isVirtualCategory($0) && $0 != selectedCategoryId }
        prefetchCategories(ids: Array(ids.prefix(4)))
    }

    private func prefetchAdjacentCategories(around currentCategoryId: String) {
        guard let currentIndex = categories.firstIndex(where: { $0.id == currentCategoryId }) else { return }
        let candidateIndexes = [currentIndex + 1, currentIndex + 2, currentIndex - 1]
        let ids = candidateIndexes.compactMap { index -> String? in
            guard categories.indices.contains(index) else { return nil }
            let id = categories[index].id
            guard !Self.isVirtualCategory(id) else { return nil }
            return id
        }
        prefetchCategories(ids: ids)
    }

    private func prefetchCategories(ids: [String]) {
        guard !ids.isEmpty else { return }
        prefetchTask?.cancel()
        prefetchTask = Task(priority: .utility) {
            for id in ids {
                if Task.isCancelled { return }
                if categorySeriesCache[id] != nil { continue }
                guard let fetched = try? await APIClient.shared.getSeries(categoryId: id) else { continue }
                categorySeriesCache[id] = fetched
                prefetchCoverImages(from: fetched.map(\.cover))
            }
        }
    }

    private static func isVirtualCategory(_ id: String) -> Bool {
        id == Self.allId || id == Self.recentId || id == Self.continueId || id == Self.novidadesId
    }

    private func preferredCategoryId(in categories: [SeriesCategory]) -> String? {
        firstNonVirtualCategoryWithContent(in: categories) ?? categories.first(where: { !Self.isVirtualCategory($0.id) })?.id ?? categories.first?.id
    }

    private func resolvePreferredSelection() {
        guard !categories.isEmpty else {
            selectedCategoryId = nil
            return
        }

        if let selectedCategoryId,
           categories.contains(where: { $0.id == selectedCategoryId }),
           !Self.isVirtualCategory(selectedCategoryId) {
            return
        }

        selectedCategoryId = preferredCategoryId(in: categories)
    }

    private func firstNonVirtualCategoryWithContent(
        in categories: [SeriesCategory]? = nil,
        excluding excludedCategoryId: String? = nil
    ) -> String? {
        let sourceCategories = categories ?? self.categories
        for category in sourceCategories where !Self.isVirtualCategory(category.id) {
            if category.id == excludedCategoryId { continue }
            if categoryHasSeries(category.id) {
                return category.id
            }
        }
        return nil
    }

    private func categoryHasSeries(_ categoryId: String) -> Bool {
        if let cached = categorySeriesCache[categoryId], !cached.isEmpty {
            return true
        }
        guard !allSeries.isEmpty else { return false }
        return allSeries.contains { seriesMatchesCategory($0, categoryId: categoryId) }
    }

    private func buildCategoriesFromSeries(_ items: [SeriesInfo], hiddenCategoryIds: Set<String>) -> [SeriesCategory] {
        var seenIds = Set<String>()
        var output: [SeriesCategory] = []
        for item in items {
            let ids = (item.categoryIds ?? [])
                .map(normalizedCategoryID)
                .filter { !$0.isEmpty }
            for id in ids {
                if hiddenCategoryIds.contains(id) || seenIds.contains(id) { continue }
                seenIds.insert(id)
                let fallbackName = String.localizedStringWithFormat(String(localized: "live.category_fallback"), id)
                output.append(SeriesCategory(categoryId: id, categoryName: fallbackName))
            }
        }
        return output.sorted { $0.categoryName.localizedCaseInsensitiveCompare($1.categoryName) == .orderedAscending }
    }

    private func normalizedCategoryID(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if let asInt = Int(trimmed) {
            return String(asInt)
        }
        return trimmed
    }

    private func syncSessionContextIfNeeded() {
        let newFingerprint = resolvedSessionFingerprint()
        if activeSessionFingerprint == nil {
            activeSessionFingerprint = newFingerprint
            return
        }
        guard activeSessionFingerprint != newFingerprint else { return }
        let previousFingerprint = activeSessionFingerprint ?? "anonymous"
        removeCacheNamespace(for: previousFingerprint)
        activeSessionFingerprint = newFingerprint
        categorySeriesCache.removeAll()
        categories = []
        seriesList = []
        allSeries = []
        selectedCategoryId = nil
    }

    private func resolvedSessionFingerprint() -> String {
        let fingerprint = APIClient.shared.sessionFingerprint.trimmingCharacters(in: .whitespacesAndNewlines)
        return fingerprint.isEmpty ? "anonymous" : fingerprint
    }

    private func namespacedKey(prefix: String, sessionFingerprint: String? = nil) -> String {
        let fingerprint = sessionFingerprint ?? activeSessionFingerprint ?? resolvedSessionFingerprint()
        return "\(prefix)_\(fingerprint)"
    }

    private func categoriesCacheKey() -> String {
        namespacedKey(prefix: Self.categoriesCacheKeyPrefix)
    }

    private func categoriesCacheTimestampKey() -> String {
        namespacedKey(prefix: Self.categoriesCacheTimestampKeyPrefix)
    }

    private func allSeriesCacheKey() -> String {
        namespacedKey(prefix: Self.allSeriesCacheKeyPrefix)
    }

    private func allSeriesCacheTimestampKey() -> String {
        namespacedKey(prefix: Self.allSeriesCacheTimestampKeyPrefix)
    }

    private func selectedCategoryKey() -> String {
        namespacedKey(prefix: Self.selectedCategoryKeyPrefix)
    }

    private func clearPersistedSeriesCaches() {
        let defaults = UserDefaults.standard
        let prefixes = [
            Self.categoriesCacheKeyPrefix,
            Self.categoriesCacheTimestampKeyPrefix,
            Self.allSeriesCacheKeyPrefix,
            Self.allSeriesCacheTimestampKeyPrefix,
            Self.selectedCategoryKeyPrefix
        ]
        for key in defaults.dictionaryRepresentation().keys {
            if prefixes.contains(where: { key.hasPrefix($0) }) {
                defaults.removeObject(forKey: key)
            }
        }
    }

    private func removeCacheNamespace(for sessionFingerprint: String) {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: namespacedKey(prefix: Self.categoriesCacheKeyPrefix, sessionFingerprint: sessionFingerprint))
        defaults.removeObject(forKey: namespacedKey(prefix: Self.categoriesCacheTimestampKeyPrefix, sessionFingerprint: sessionFingerprint))
        defaults.removeObject(forKey: namespacedKey(prefix: Self.allSeriesCacheKeyPrefix, sessionFingerprint: sessionFingerprint))
        defaults.removeObject(forKey: namespacedKey(prefix: Self.allSeriesCacheTimestampKeyPrefix, sessionFingerprint: sessionFingerprint))
        defaults.removeObject(forKey: namespacedKey(prefix: Self.selectedCategoryKeyPrefix, sessionFingerprint: sessionFingerprint))
    }

    private func persistCategoriesToDisk(_ categories: [SeriesCategory]) {
        let baseCategories = categories.filter { !Self.isVirtualCategory($0.id) }
        guard !baseCategories.isEmpty else {
            AppLogger.catalog.warning("persistCategoriesToDisk(series) skipped — empty categories, refusing to overwrite cache")
            return
        }
        let payload = baseCategories.map(CachedSeriesCategory.init)
        guard let data = try? JSONEncoder().encode(payload) else {
            AppLogger.catalog.error("persistCategoriesToDisk(series) — JSON encode failed for \(baseCategories.count) items")
            return
        }
        let defaults = UserDefaults.standard
        defaults.set(data, forKey: categoriesCacheKey())
        defaults.set(Date().timeIntervalSince1970, forKey: categoriesCacheTimestampKey())
        AppLogger.catalog.info("persistCategoriesToDisk(series) — saved \(baseCategories.count) categories")
    }

    private func loadCategoriesFromDisk(includeStale: Bool) -> [SeriesCategory]? {
        let defaults = UserDefaults.standard
        guard let data = defaults.data(forKey: categoriesCacheKey()),
              let payload = try? JSONDecoder().decode([CachedSeriesCategory].self, from: data) else {
            return nil
        }
        let timestamp = defaults.double(forKey: categoriesCacheTimestampKey())
        let age = Date().timeIntervalSince1970 - timestamp
        let isFresh = timestamp > 0 && age <= Self.categoriesCacheTTL
        guard includeStale || isFresh else { return nil }
        return payload.map(\.model)
    }

    private func persistAllSeriesToDisk(_ series: [SeriesInfo]) {
        guard !series.isEmpty else {
            AppLogger.catalog.warning("persistAllSeriesToDisk skipped — empty array, refusing to overwrite cache")
            return
        }
        let payload = series.map(CachedSeriesInfo.init)
        guard let data = try? JSONEncoder().encode(payload) else {
            AppLogger.catalog.error("persistAllSeriesToDisk — JSON encode failed for \(series.count) items")
            return
        }
        let defaults = UserDefaults.standard
        defaults.set(data, forKey: allSeriesCacheKey())
        defaults.set(Date().timeIntervalSince1970, forKey: allSeriesCacheTimestampKey())
        AppLogger.catalog.info("persistAllSeriesToDisk — saved \(series.count) series")
    }

    private func loadAllSeriesFromDisk(includeStale: Bool) -> [SeriesInfo]? {
        let defaults = UserDefaults.standard
        guard let data = defaults.data(forKey: allSeriesCacheKey()),
              let payload = try? JSONDecoder().decode([CachedSeriesInfo].self, from: data) else {
            return nil
        }
        let timestamp = defaults.double(forKey: allSeriesCacheTimestampKey())
        let age = Date().timeIntervalSince1970 - timestamp
        let isFresh = timestamp > 0 && age <= Self.allSeriesCacheTTL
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

    private func prefetchCoverImages(from values: [String?]) {
        let urls = values
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        SeriesImageWarmupCache.prefetch(urlStrings: urls, limit: 90)
    }

    private func recomputeFilteredSeries() {
        let trimmedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        var list = ParentalControl.shared.filterSeries(seriesList)
        let hiddenCategories = AppSettingsStore.hiddenCategoryIDs(for: .series)
        if !hiddenCategories.isEmpty {
            list = list.filter { item in
                let streamCategories = Set(item.categoryIds ?? [])
                return streamCategories.isEmpty || streamCategories.isDisjoint(with: hiddenCategories)
            }
        }
        if !trimmedSearch.isEmpty {
            list = list.filter { $0.name.localizedCaseInsensitiveContains(trimmedSearch) }
        }
        switch sortOrder {
        case .name: list.sort { $0.name < $1.name }
        case .rating: list.sort { ($0.rating5based ?? 0) > ($1.rating5based ?? 0) }
        case .added: list.sort { ($0.releaseDate ?? "") > ($1.releaseDate ?? "") }
        }
        filteredSeries = list
    }
}

private enum SeriesImageWarmupCache {
    private static var scheduled = Set<String>()
    private static let queue = DispatchQueue(label: "alphax.series.image.warmup")

    static func prefetch(urlStrings: [String], limit: Int) {
        guard !urlStrings.isEmpty else { return }
        let normalized = Array(Set(urlStrings)).prefix(max(limit, 0))
        for value in normalized {
            guard let rawURL = URL(string: value) else { continue }
            let candidates = AlphaXImageURLSanitizer.candidateURLs(from: rawURL)
            guard let url = candidates.first else { continue }

            let shouldSchedule = queue.sync { () -> Bool in
                if scheduled.contains(url.absoluteString) { return false }
                scheduled.insert(url.absoluteString)
                return true
            }
            guard shouldSchedule else { continue }

            var request = URLRequest(url: url)
            request.cachePolicy = .returnCacheDataElseLoad
            request.timeoutInterval = 18
            URLSession.shared.dataTask(with: request).resume()
        }
    }

    static func reset() {
        queue.sync {
            scheduled.removeAll()
        }
    }
}
