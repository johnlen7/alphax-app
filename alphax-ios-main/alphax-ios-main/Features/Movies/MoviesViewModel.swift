// AlphaX — Movies ViewModel
// VOD categories with virtual "Todos" + "Recentes", streams, search

import Foundation
import Combine

@MainActor
final class MoviesViewModel: ObservableObject {
    @Published var categories: [VodCategory] = []
    @Published var movies: [VodStream] = [] {
        didSet { recomputeFilteredMovies() }
    }
    @Published var allMovies: [VodStream] = [] // cached for virtual categories
    @Published var selectedCategoryId: String?
    @Published var searchText: String = ""
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var sortOrder: SortOrder = .name {
        didSet { recomputeFilteredMovies() }
    }
    @Published private(set) var filteredMovies: [VodStream] = []

    private var categoryMoviesCache: [String: [VodStream]] = [:]
    private var prefetchTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    private var activeSessionFingerprint: String?

    private static let categoriesCacheKeyPrefix = "movies_categories_cache_v1"
    private static let categoriesCacheTimestampKeyPrefix = "movies_categories_cache_v1_timestamp"
    private static let allMoviesCacheKeyPrefix = "movies_all_streams_cache_v1"
    private static let allMoviesCacheTimestampKeyPrefix = "movies_all_streams_cache_v1_timestamp"
    private static let selectedCategoryKeyPrefix = "movies_selected_category_id_v1"
    private static let categoriesCacheTTL: TimeInterval = 24 * 60 * 60
    private static let allMoviesCacheTTL: TimeInterval = 24 * 60 * 60

    private struct CachedVodCategory: Codable {
        let categoryId: String
        let categoryName: String

        init(_ category: VodCategory) {
            categoryId = category.id
            categoryName = category.categoryName
        }

        var model: VodCategory {
            VodCategory(categoryId: categoryId, categoryName: categoryName)
        }
    }

    private struct CachedVodStream: Codable {
        let num: Int?
        let name: String
        let streamType: String?
        let streamId: Int
        let streamIcon: String?
        let rating: String?
        let rating5based: Double?
        let added: String?
        let categoryIds: [String]?
        let containerExtension: String?
        let customSid: String?
        let directSource: String?

        init(_ stream: VodStream) {
            num = stream.num
            name = stream.name
            streamType = stream.streamType
            streamId = stream.streamId
            streamIcon = stream.streamIcon
            rating = stream.rating
            rating5based = stream.rating5based
            added = stream.added
            categoryIds = stream.categoryIds
            containerExtension = stream.containerExtension
            customSid = stream.customSid
            directSource = stream.directSource
        }

        var model: VodStream {
            VodStream(
                num: num,
                name: name,
                streamType: streamType,
                streamId: streamId,
                streamIcon: streamIcon,
                rating: rating,
                rating5based: rating5based,
                added: added,
                categoryIds: categoryIds,
                containerExtension: containerExtension,
                customSid: customSid,
                directSource: directSource
            )
        }
    }
    
    /// Virtual category IDs (same as webOS: "Todos", "Recentes")
    static let allId = "__all__"
    static let recentId = "__recentes__"
    static let continueId = "__continue__"
    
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

    /// Number of items currently displayed
    var itemCount: Int { filteredMovies.count }

    init() {
        $searchText
            .removeDuplicates()
            .debounce(for: .milliseconds(200), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.recomputeFilteredMovies()
            }
            .store(in: &cancellables)
    }

    func resetCatalogCache(clearPersistedCache: Bool = false) {
        prefetchTask?.cancel()
        prefetchTask = nil
        categoryMoviesCache.removeAll()
        categories = []
        movies = []
        allMovies = []
        selectedCategoryId = nil
        searchText = ""
        errorMessage = nil
        isLoading = false
        filteredMovies = []
        ImageWarmupCache.reset()
        if clearPersistedCache {
            clearPersistedMovieCaches()
        }
    }
    
    func loadCategories() async {
        syncSessionContextIfNeeded()
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        let hiddenCategories = Set(AppSettingsStore.hiddenCategoryIDs(for: .vod).map(normalizedCategoryID))

        if !categories.isEmpty && (!allMovies.isEmpty || !categoryMoviesCache.isEmpty) {
            resolvePreferredSelection()
            if movies.isEmpty {
                await loadMovies()
            }
            return
        }

        let hasCachedContent = hydrateFromDiskCache(hiddenCategoryIds: hiddenCategories)
        if hasCachedContent {
            resolvePreferredSelection()
            if movies.isEmpty {
                await loadMovies()
            }
            refreshCatalogInBackground(hiddenCategoryIds: hiddenCategories)
            return
        }

        await refreshCatalogFromNetwork(hiddenCategoryIds: hiddenCategories, updateErrorState: true)
    }
    
    func loadMovies() async {
        syncSessionContextIfNeeded()
        do {
            if selectedCategoryId == nil || !categories.contains(where: { $0.id == selectedCategoryId }) {
                resolvePreferredSelection()
            }

            guard let currentCategoryId = selectedCategoryId else {
                movies = []
                return
            }
            persistSelectedCategoryId(currentCategoryId)

            if currentCategoryId == Self.continueId {
                let items = PlaybackProgressStore.shared.localContinueItemsForMovies()
                movies = items.compactMap { item -> VodStream? in
                    guard let idStr = item.content_id, let streamId = Int(idStr) else { return nil }
                    return VodStream(
                        num: nil,
                        name: item.content_name ?? "",
                        streamType: nil,
                        streamId: streamId,
                        streamIcon: item.content_poster,
                        rating: nil,
                        rating5based: nil,
                        added: nil,
                        categoryIds: nil,
                        containerExtension: nil,
                        customSid: nil,
                        directSource: nil
                    )
                }
                return
            } else if currentCategoryId == Self.allId {
                let all = try await loadAllMoviesIfNeeded()
                movies = all
            } else if currentCategoryId == Self.recentId {
                let all = try await loadAllMoviesIfNeeded()
                movies = all.sorted { ($0.added ?? "") > ($1.added ?? "") }
            } else if let cached = categoryMoviesCache[currentCategoryId] {
                movies = cached
            } else if !allMovies.isEmpty {
                let localFiltered = allMovies.filter { movieMatchesCategory($0, categoryId: currentCategoryId) }
                if !localFiltered.isEmpty {
                    categoryMoviesCache[currentCategoryId] = localFiltered
                    movies = localFiltered
                } else {
                    let fetched = try await APIClient.shared.getVodStreams(categoryId: currentCategoryId)
                    categoryMoviesCache[currentCategoryId] = fetched
                    movies = fetched
                }
            } else {
                let fetched = try await APIClient.shared.getVodStreams(categoryId: currentCategoryId)
                categoryMoviesCache[currentCategoryId] = fetched
                movies = fetched
            }

            if movies.isEmpty,
               currentCategoryId != Self.allId,
               currentCategoryId != Self.recentId,
               let fallbackCategoryId = firstNonVirtualCategoryWithContent(excluding: currentCategoryId) {
                selectedCategoryId = fallbackCategoryId
                if let cached = categoryMoviesCache[fallbackCategoryId] {
                    movies = cached
                } else {
                    let fetched = try await APIClient.shared.getVodStreams(categoryId: fallbackCategoryId)
                    categoryMoviesCache[fallbackCategoryId] = fetched
                    movies = fetched
                }
                persistSelectedCategoryId(selectedCategoryId)
            }

            prefetchPosterImages(from: movies.map(\.streamIcon))
            prefetchAdjacentCategories(around: selectedCategoryId ?? currentCategoryId)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadAllMoviesIfNeeded() async throws -> [VodStream] {
        if !allMovies.isEmpty {
            return allMovies
        }

        if let freshCached = loadAllMoviesFromDisk(includeStale: false), !freshCached.isEmpty {
            allMovies = freshCached
            prefetchPosterImages(from: freshCached.map(\.streamIcon))
            return freshCached
        }

        let staleCached = loadAllMoviesFromDisk(includeStale: true)
        do {
            let fetched = try await APIClient.shared.getVodStreams(categoryId: nil)
            allMovies = fetched
            persistAllMoviesToDisk(fetched)
            prefetchPosterImages(from: fetched.map(\.streamIcon))
            return fetched
        } catch {
            if let staleCached, !staleCached.isEmpty {
                allMovies = staleCached
                prefetchPosterImages(from: staleCached.map(\.streamIcon))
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
        AppLogger.catalog.info("Movies refreshCatalogFromNetwork — starting")
        do {
            var cats = try await APIClient.shared.getVodCategories()
            AppLogger.catalog.info("Movies — fetched \(cats.count) vod categories from API")
            if !hiddenCategoryIds.isEmpty {
                cats.removeAll { hiddenCategoryIds.contains(normalizedCategoryID($0.id)) }
            }
            if cats.isEmpty {
                AppLogger.catalog.warning("Movies — categories empty after filtering, falling back to full stream fetch")
                let fetchedAllMovies = try await APIClient.shared.getVodStreams(categoryId: nil)
                AppLogger.catalog.info("Movies — fetched \(fetchedAllMovies.count) streams for category derivation")
                allMovies = fetchedAllMovies
                persistAllMoviesToDisk(fetchedAllMovies)
                cats = buildCategoriesFromMovies(fetchedAllMovies, hiddenCategoryIds: hiddenCategoryIds)
            }

            categories = withVirtualCategories(cats)
            persistCategoriesToDisk(cats)
            resolvePreferredSelection()
            await loadMovies()
            prefetchInitialCategories()
            errorMessage = nil
            AppLogger.catalog.info("Movies refreshCatalogFromNetwork — done: \(self.categories.count) categories, \(self.movies.count) movies displayed")
        } catch {
            AppLogger.catalog.error("Movies — categories fetch failed: \(error.localizedDescription, privacy: .public), trying stream fallback")
            do {
                let fallbackItems = try await APIClient.shared.getVodStreams(categoryId: nil)
                AppLogger.catalog.info("Movies — fallback fetched \(fallbackItems.count) streams")
                allMovies = fallbackItems
                persistAllMoviesToDisk(fallbackItems)
                let cats = buildCategoriesFromMovies(fallbackItems, hiddenCategoryIds: hiddenCategoryIds)
                categories = withVirtualCategories(cats)
                persistCategoriesToDisk(cats)
                resolvePreferredSelection()
                await loadMovies()
                prefetchInitialCategories()
                errorMessage = nil
            } catch {
                AppLogger.catalog.error("Movies — both category and stream fetch failed: \(error.localizedDescription, privacy: .public)")
                if updateErrorState || (categories.isEmpty && movies.isEmpty) {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func hydrateFromDiskCache(hiddenCategoryIds: Set<String>) -> Bool {
        var hasCachedContent = false

        if let cachedAllMovies = loadAllMoviesFromDisk(includeStale: true), !cachedAllMovies.isEmpty {
            allMovies = cachedAllMovies
            hasCachedContent = true
        }

        if let cachedCategories = loadCategoriesFromDisk(includeStale: true), !cachedCategories.isEmpty {
            let filtered = cachedCategories.filter { !hiddenCategoryIds.contains(normalizedCategoryID($0.id)) }
            if !filtered.isEmpty {
                categories = withVirtualCategories(filtered)
                hasCachedContent = true
            }
        }

        if categories.isEmpty, !allMovies.isEmpty {
            categories = withVirtualCategories(
                buildCategoriesFromMovies(allMovies, hiddenCategoryIds: hiddenCategoryIds)
            )
            hasCachedContent = true
        }

        if let persistedSelection = loadPersistedSelectedCategoryId(),
           categories.contains(where: { $0.id == persistedSelection }) {
            selectedCategoryId = persistedSelection
        }

        return hasCachedContent
    }

    private func withVirtualCategories(_ baseCategories: [VodCategory]) -> [VodCategory] {
        var output = baseCategories.filter { !Self.isVirtualCategory($0.id) }
        let todos = VodCategory(categoryId: Self.allId, categoryName: String(localized: "category.all"))
        let recentes = VodCategory(categoryId: Self.recentId, categoryName: String(localized: "category.recent"))
        let continuar = VodCategory(categoryId: Self.continueId, categoryName: String(localized: "continue_watching.title"))
        output.insert(recentes, at: 0)
        output.insert(todos, at: 0)
        output.insert(continuar, at: 0)
        return output
    }

    private func movieMatchesCategory(_ movie: VodStream, categoryId: String) -> Bool {
        let normalizedCategory = normalizedCategoryID(categoryId)
        guard !normalizedCategory.isEmpty else { return false }
        let ids = (movie.categoryIds ?? []).map(normalizedCategoryID)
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
                if categoryMoviesCache[id] != nil { continue }
                guard let fetched = try? await APIClient.shared.getVodStreams(categoryId: id) else { continue }
                categoryMoviesCache[id] = fetched
                prefetchPosterImages(from: fetched.map(\.streamIcon))
            }
        }
    }

    private static func isVirtualCategory(_ id: String) -> Bool {
        id == Self.allId || id == Self.recentId || id == Self.continueId
    }

    private func preferredCategoryId(in categories: [VodCategory]) -> String? {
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
        in categories: [VodCategory]? = nil,
        excluding excludedCategoryId: String? = nil
    ) -> String? {
        let sourceCategories = categories ?? self.categories
        for category in sourceCategories where !Self.isVirtualCategory(category.id) {
            if category.id == excludedCategoryId { continue }
            if categoryHasMovies(category.id) {
                return category.id
            }
        }
        return nil
    }

    private func categoryHasMovies(_ categoryId: String) -> Bool {
        if let cached = categoryMoviesCache[categoryId], !cached.isEmpty {
            return true
        }
        guard !allMovies.isEmpty else { return false }
        return allMovies.contains { movieMatchesCategory($0, categoryId: categoryId) }
    }

    private func buildCategoriesFromMovies(_ movies: [VodStream], hiddenCategoryIds: Set<String>) -> [VodCategory] {
        var seenIds = Set<String>()
        var output: [VodCategory] = []
        for movie in movies {
            let ids = (movie.categoryIds ?? [])
                .map(normalizedCategoryID)
                .filter { !$0.isEmpty }
            for id in ids {
                if hiddenCategoryIds.contains(id) || seenIds.contains(id) { continue }
                seenIds.insert(id)
                let fallbackName = String.localizedStringWithFormat(String(localized: "live.category_fallback"), id)
                output.append(VodCategory(categoryId: id, categoryName: fallbackName))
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
        categoryMoviesCache.removeAll()
        categories = []
        movies = []
        allMovies = []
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

    private func allMoviesCacheKey() -> String {
        namespacedKey(prefix: Self.allMoviesCacheKeyPrefix)
    }

    private func allMoviesCacheTimestampKey() -> String {
        namespacedKey(prefix: Self.allMoviesCacheTimestampKeyPrefix)
    }

    private func selectedCategoryKey() -> String {
        namespacedKey(prefix: Self.selectedCategoryKeyPrefix)
    }

    private func clearPersistedMovieCaches() {
        let defaults = UserDefaults.standard
        let prefixes = [
            Self.categoriesCacheKeyPrefix,
            Self.categoriesCacheTimestampKeyPrefix,
            Self.allMoviesCacheKeyPrefix,
            Self.allMoviesCacheTimestampKeyPrefix,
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
        defaults.removeObject(forKey: namespacedKey(prefix: Self.allMoviesCacheKeyPrefix, sessionFingerprint: sessionFingerprint))
        defaults.removeObject(forKey: namespacedKey(prefix: Self.allMoviesCacheTimestampKeyPrefix, sessionFingerprint: sessionFingerprint))
        defaults.removeObject(forKey: namespacedKey(prefix: Self.selectedCategoryKeyPrefix, sessionFingerprint: sessionFingerprint))
    }

    private func persistCategoriesToDisk(_ categories: [VodCategory]) {
        let baseCategories = categories.filter { !Self.isVirtualCategory($0.id) }
        guard !baseCategories.isEmpty else {
            AppLogger.catalog.warning("persistCategoriesToDisk(vod) skipped — empty categories, refusing to overwrite cache")
            return
        }
        let payload = baseCategories.map(CachedVodCategory.init)
        guard let data = try? JSONEncoder().encode(payload) else {
            AppLogger.catalog.error("persistCategoriesToDisk(vod) — JSON encode failed for \(baseCategories.count) items")
            return
        }
        let defaults = UserDefaults.standard
        defaults.set(data, forKey: categoriesCacheKey())
        defaults.set(Date().timeIntervalSince1970, forKey: categoriesCacheTimestampKey())
        AppLogger.catalog.info("persistCategoriesToDisk(vod) — saved \(baseCategories.count) categories")
    }

    private func loadCategoriesFromDisk(includeStale: Bool) -> [VodCategory]? {
        let defaults = UserDefaults.standard
        guard let data = defaults.data(forKey: categoriesCacheKey()),
              let payload = try? JSONDecoder().decode([CachedVodCategory].self, from: data) else {
            return nil
        }
        let timestamp = defaults.double(forKey: categoriesCacheTimestampKey())
        let age = Date().timeIntervalSince1970 - timestamp
        let isFresh = timestamp > 0 && age <= Self.categoriesCacheTTL
        guard includeStale || isFresh else { return nil }
        return payload.map(\.model)
    }

    private func persistAllMoviesToDisk(_ movies: [VodStream]) {
        guard !movies.isEmpty else {
            AppLogger.catalog.warning("persistAllMoviesToDisk skipped — empty array, refusing to overwrite cache")
            return
        }
        let payload = movies.map(CachedVodStream.init)
        guard let data = try? JSONEncoder().encode(payload) else {
            AppLogger.catalog.error("persistAllMoviesToDisk — JSON encode failed for \(movies.count) items")
            return
        }
        let defaults = UserDefaults.standard
        defaults.set(data, forKey: allMoviesCacheKey())
        defaults.set(Date().timeIntervalSince1970, forKey: allMoviesCacheTimestampKey())
        AppLogger.catalog.info("persistAllMoviesToDisk — saved \(movies.count) movies")
    }

    private func loadAllMoviesFromDisk(includeStale: Bool) -> [VodStream]? {
        let defaults = UserDefaults.standard
        guard let data = defaults.data(forKey: allMoviesCacheKey()),
              let payload = try? JSONDecoder().decode([CachedVodStream].self, from: data) else {
            return nil
        }
        let timestamp = defaults.double(forKey: allMoviesCacheTimestampKey())
        let age = Date().timeIntervalSince1970 - timestamp
        let isFresh = timestamp > 0 && age <= Self.allMoviesCacheTTL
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

    private func prefetchPosterImages(from values: [String?]) {
        let urls = values
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let limit = NetworkMonitor.shared.isExpensive ? 15 : 30
        ImageWarmupCache.prefetch(urlStrings: urls, limit: limit)
    }

    private func recomputeFilteredMovies() {
        let trimmedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        var list = ParentalControl.shared.filterVodStreams(movies)
        let hiddenCategories = AppSettingsStore.hiddenCategoryIDs(for: .vod)
        if !hiddenCategories.isEmpty {
            list = list.filter { movie in
                let streamCategories = Set(movie.categoryIds ?? [])
                return streamCategories.isEmpty || streamCategories.isDisjoint(with: hiddenCategories)
            }
        }
        if !trimmedSearch.isEmpty {
            list = list.filter { $0.name.localizedCaseInsensitiveContains(trimmedSearch) }
        }
        switch sortOrder {
        case .name: list.sort { $0.name < $1.name }
        case .rating: list.sort { ($0.rating5based ?? 0) > ($1.rating5based ?? 0) }
        case .added: list.sort { ($0.added ?? "") > ($1.added ?? "") }
        }
        filteredMovies = list
    }
}

private enum ImageWarmupCache {
    private static var scheduled = Set<String>()
    private static let queue = DispatchQueue(label: "alphax.image.warmup")
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache.shared
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.allowsConstrainedNetworkAccess = false
        return URLSession(configuration: configuration)
    }()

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
            session.dataTask(with: request).resume()
        }
    }

    static func reset() {
        queue.sync {
            scheduled.removeAll()
        }
    }
}
