// AlphaX — Stream URL builder and AVPlayer URL provider
// Live HLS, VOD MP4/MKV, Series MP4/MKV — uses container_extension when available

import Foundation
import AVFoundation

enum StreamPlayer {
    private static let liveFallbackExtensions = ["m3u8", "ts"]
    private static let vodSafeFallbackExtensions = ["m3u8", "mp4", "mkv"]
    private static let seriesSafeFallbackExtensions = ["m3u8", "mp4", "mkv"]
    private static let maxPlaybackCandidates = 10

    private static let safePathCharacterSet: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: "/?#[]@!$&'()*+,;=")
        return set
    }()

    private static func encodePathComponent(_ raw: String) -> String? {
        raw.addingPercentEncoding(withAllowedCharacters: safePathCharacterSet)
    }

    private static func makeStreamURL(pathComponents: [String], pathExtension: String, forceHTTP: Bool = false) -> URL? {
        guard var components = URLComponents(string: APIClient.shared.streamBase) else { return nil }
        if forceHTTP, components.scheme?.lowercased() == "https" {
            components.scheme = "http"
            if components.port == 443 {
                components.port = nil
            }
        }
        let encodedPathComponents = pathComponents.compactMap(encodePathComponent)
        guard encodedPathComponents.count == pathComponents.count else { return nil }
        let ext = encodePathComponent(pathExtension) ?? "mp4"

        var encodedPath = components.percentEncodedPath
        if !encodedPath.hasSuffix("/") {
            encodedPath.append("/")
        }
        encodedPath.append(encodedPathComponents.joined(separator: "/"))
        encodedPath.append(".\(ext)")
        components.percentEncodedPath = encodedPath

        return components.url
    }

    private static func urlBySettingScheme(_ scheme: String, for url: URL) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        components.scheme = scheme
        if scheme == "https", components.port == 80 {
            components.port = nil
        }
        if scheme == "http", components.port == 443 {
            components.port = nil
        }
        return components.url
    }

    private static func schemeVariants(for url: URL, contentType: PlaybackContentType) -> [URL] {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) else {
            return [url]
        }
        guard contentType == .live else {
            // VOD/series: keep original scheme first, add alternate as fallback.
            var urls: [URL] = []
            appendIfUnique(&urls, url)
            if let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) {
                let altScheme = scheme == "https" ? "http" : "https"
                appendIfUnique(&urls, urlBySettingScheme(altScheme, for: url))
            }
            return urls
        }
        var urls: [URL] = []
        appendIfUnique(&urls, url)
        // Never prefer HTTP over HTTPS when source already came as HTTPS.
        if scheme == "https" {
            appendIfUnique(&urls, urlBySettingScheme("http", for: url))
        } else {
            appendIfUnique(&urls, urlBySettingScheme("https", for: url))
        }
        return urls
    }

    private static func normalizeDirectSource(_ raw: String?) -> URL? {
        guard var source = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !source.isEmpty else {
            return nil
        }

        if source.hasPrefix("//") {
            source = "https:\(source)"
        }

        if let directURL = URL(string: source), ["http", "https"].contains(directURL.scheme?.lowercased()) {
            return directURL
        }

        let base = APIClient.shared.streamBase.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if source.hasPrefix("/") {
            source = "\(base)/\(source.dropFirst())"
        } else {
            source = "\(base)/\(source)"
        }

        if let absoluteURL = URL(string: source),
           ["http", "https"].contains(absoluteURL.scheme?.lowercased()) {
            return absoluteURL
        }

        let encoded = source.replacingOccurrences(of: " ", with: "%20")
        if let url = URL(string: encoded) {
            return url
        }
        return nil
    }

    private static func appendIfUnique(_ urls: inout [URL], _ url: URL?) {
        guard let url else { return }
        if urls.contains(where: { $0.absoluteString == url.absoluteString }) { return }
        urls.append(url)
    }

    private enum PlaybackContentType {
        case live
        case vod
        case series
    }

    private static func cachedContentType(for contentType: PlaybackContentType) -> StreamFormatCache.ContentType {
        switch contentType {
        case .live: return .live
        case .vod: return .vod
        case .series: return .series
        }
    }

    private static func fallbackExtensions(for primary: URL, contentType: PlaybackContentType) -> [String] {
        var extensionsToUse: [String]
        switch contentType {
        case .live:
            extensionsToUse = liveFallbackExtensions
        case .vod:
            extensionsToUse = vodSafeFallbackExtensions
        case .series:
            extensionsToUse = seriesSafeFallbackExtensions
        }

        if contentType != .live {
            // TS is only considered for VOD/series when provider hints it supports TS media.
            let shouldIncludeTS = primary.pathExtension.lowercased() == "ts"
            if shouldIncludeTS {
                extensionsToUse.insert("ts", at: 2)
            }
        }
        return extensionsToUse
    }

    private static func fallbackURLs(from primary: URL, contentType: PlaybackContentType) -> [URL] {
        let extensionsToUse = fallbackExtensions(for: primary, contentType: contentType)
        var urls: [URL] = []
        let currentExt = primary.pathExtension.lowercased()
        guard !currentExt.isEmpty else {
            appendIfUnique(&urls, primary)
            return urls
        }

        if contentType == .live {
            var base = primary
            base.deletePathExtension()
            for fallbackExt in extensionsToUse {
                var candidate = base
                candidate.appendPathExtension(fallbackExt)
                appendIfUnique(&urls, candidate)
            }
            return urls
        }

        appendIfUnique(&urls, primary)
        for fallbackExt in extensionsToUse where fallbackExt != currentExt {
            var candidate = primary
            candidate.deletePathExtension()
            candidate.appendPathExtension(fallbackExt)
            appendIfUnique(&urls, candidate)
        }
        return urls
    }

    private static func preferredPathExtension(
        fallback defaultExt: String,
        containerExtension: String?,
        contentType: PlaybackContentType
    ) -> String {
        if contentType == .live {
            switch AppSettingsStore.streamFormat {
            case .automatic:
                let ext = (containerExtension ?? defaultExt).trimmingCharacters(in: .whitespacesAndNewlines)
                return ext.isEmpty ? defaultExt : ext
            case .m3u8:
                return "m3u8"
            case .ts:
                return "ts"
            case .mp4:
                return "mp4"
            }
        }

        // VOD/series canonical startup path: honor declared container extension first.
        let declared = containerExtension?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        if !declared.isEmpty {
            return declared
        }
        return defaultExt
    }

    private static func playbackChain(
        primaryURL: URL?,
        directSource: String?,
        contentType: PlaybackContentType
    ) -> [URL] {
        var urls: [URL] = []
        let shouldUseAutomaticFallbacks = AppSettingsStore.playbackMode == .automatic

        let directURL = normalizeDirectSource(directSource)

        if contentType == .live {
            func appendLiveCandidates(from baseURL: URL?) {
                guard let baseURL else { return }
                let roots: [URL] = shouldUseAutomaticFallbacks
                    ? fallbackURLs(from: baseURL, contentType: .live)
                    : [baseURL]
                for root in roots {
                    for variant in schemeVariants(for: root, contentType: .live) {
                        appendIfUnique(&urls, variant)
                        if urls.count >= maxPlaybackCandidates { return }
                    }
                }
            }

            if let directURL {
                appendLiveCandidates(from: directURL)
            }
            if urls.count < maxPlaybackCandidates {
                appendLiveCandidates(from: primaryURL)
            }
            let limited = Array(urls.prefix(maxPlaybackCandidates))
            return StreamFormatCache.prioritize(limited, for: cachedContentType(for: contentType))
        }

        // VOD/series startup path is deterministic:
        // 1) exact direct_source
        // 2) exact canonical stream URL
        // 3) safe extension fallbacks (automatic mode only)
        appendIfUnique(&urls, directURL)
        appendIfUnique(&urls, primaryURL)

        if shouldUseAutomaticFallbacks {
            let fallbackRoot = primaryURL ?? directURL
            if let fallbackRoot {
                for fallback in fallbackURLs(from: fallbackRoot, contentType: contentType).dropFirst() {
                    appendIfUnique(&urls, fallback)
                    if urls.count >= maxPlaybackCandidates { break }
                }
            }
        }

        let limited = Array(urls.prefix(maxPlaybackCandidates))
        return StreamFormatCache.prioritize(limited, for: cachedContentType(for: contentType))
    }

    /// Generate fallback URLs for a given stream URL by trying alternate extensions.
    static func fallbackURLs(for url: URL) -> [URL] {
        Array(fallbackURLs(from: url, contentType: .vod).dropFirst())
    }
    
    /// Live: {streamBase}/live/{user}/{pass}/{stream_id}.m3u8
    static func liveURL(streamId: Int, containerExtension: String? = nil, directSource: String? = nil) -> URL? {
        livePlaybackURLs(
            streamId: streamId,
            containerExtension: containerExtension,
            directSource: directSource
        ).first
    }

    static func livePlaybackURLs(
        streamId: Int,
        containerExtension: String? = nil,
        directSource: String? = nil
    ) -> [URL] {
        guard let credentials = APIClient.shared.streamCredentials else { return [] }
        let ext = preferredPathExtension(
            fallback: "m3u8",
            containerExtension: containerExtension,
            contentType: .live
        )
        let canonical = makeStreamURL(
            pathComponents: ["live", credentials.username, credentials.password, String(streamId)],
            pathExtension: ext
        )
        return playbackChain(primaryURL: canonical, directSource: directSource, contentType: .live)
    }
    
    /// VOD: {streamBase}/movie/{user}/{pass}/{stream_id}.{ext}
    /// Uses container_extension if available (mkv, avi, etc.), defaults to mp4
    static func vodURL(
        streamId: Int,
        containerExtension: String? = nil,
        directSource: String? = nil
    ) -> URL? {
        vodPlaybackURLs(
            streamId: streamId,
            containerExtension: containerExtension,
            directSource: directSource
        ).first
    }

    static func vodPlaybackURLs(
        streamId: Int,
        containerExtension: String? = nil,
        directSource: String? = nil
    ) -> [URL] {
        guard let credentials = APIClient.shared.streamCredentials else { return [] }
        let ext = preferredPathExtension(
            fallback: "mp4",
            containerExtension: containerExtension,
            contentType: .vod
        )
        let canonical = makeStreamURL(
            pathComponents: ["movie", credentials.username, credentials.password, String(streamId)],
            pathExtension: ext,
            forceHTTP: true
        )
        return playbackChain(primaryURL: canonical, directSource: directSource, contentType: .vod)
    }
    
    /// Series: {streamBase}/series/{user}/{pass}/{episode_id}.{ext}
    /// Uses container_extension if available, defaults to mp4
    static func seriesURL(
        episodeId: String,
        containerExtension: String? = nil,
        directSource: String? = nil
    ) -> URL? {
        seriesPlaybackURLs(
            episodeId: episodeId,
            containerExtension: containerExtension,
            directSource: directSource
        ).first
    }

    static func seriesPlaybackURLs(
        episodeId: String,
        containerExtension: String? = nil,
        directSource: String? = nil
    ) -> [URL] {
        seriesPlaybackURLs(
            episodeIds: [episodeId],
            containerExtension: containerExtension,
            directSource: directSource
        )
    }

    static func seriesPlaybackURLs(
        episodeIds: [String],
        containerExtension: String? = nil,
        directSource: String? = nil
    ) -> [URL] {
        guard let credentials = APIClient.shared.streamCredentials else { return [] }
        let identifiers = episodeIds
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .reduce(into: [String]()) { acc, value in
                if !acc.contains(value) {
                    acc.append(value)
                }
            }
        guard !identifiers.isEmpty else { return [] }

        let ext = preferredPathExtension(
            fallback: "mp4",
            containerExtension: containerExtension,
            contentType: .series
        )
        let shouldUseAutomaticFallbacks = AppSettingsStore.playbackMode == .automatic

        var urls: [URL] = []
        appendIfUnique(&urls, normalizeDirectSource(directSource))
        if urls.count >= maxPlaybackCandidates {
            return Array(urls.prefix(maxPlaybackCandidates))
        }

        let canonicalRoots: [URL] = identifiers.compactMap { identifier in
            makeStreamURL(
                pathComponents: ["series", credentials.username, credentials.password, identifier],
                pathExtension: ext,
                forceHTTP: true
            )
        }
        for root in canonicalRoots {
            appendIfUnique(&urls, root)
            if urls.count >= maxPlaybackCandidates {
                return Array(urls.prefix(maxPlaybackCandidates))
            }
        }

        guard shouldUseAutomaticFallbacks else {
            return Array(urls.prefix(maxPlaybackCandidates))
        }

        let fallbackRootsByIdentifier: [[URL]] = canonicalRoots.map { root in
            Array(fallbackURLs(from: root, contentType: .series).dropFirst())
        }
        let maxFallbacks = fallbackRootsByIdentifier.map(\.count).max() ?? 0
        guard maxFallbacks > 0 else {
            return Array(urls.prefix(maxPlaybackCandidates))
        }

        for fallbackIndex in 0..<maxFallbacks {
            for roots in fallbackRootsByIdentifier where fallbackIndex < roots.count {
                appendIfUnique(&urls, roots[fallbackIndex])
                if urls.count >= maxPlaybackCandidates {
                    return Array(urls.prefix(maxPlaybackCandidates))
                }
            }
        }
        return Array(urls.prefix(maxPlaybackCandidates))
    }
}

enum StreamFormatCache {
    enum ContentType: String {
        case live
        case vod
        case series
    }

    private static let storageKey = "stream_format_cache_v1"
    private static let maxStoredEntries = 32

    struct Preference: Codable {
        let scheme: String
        let fileExtension: String?
    }

    static func prioritize(_ urls: [URL], for contentType: ContentType) -> [URL] {
        guard urls.count > 1, let preference = preference(for: contentType) else { return urls }
        // Keep caller-provided first candidate stable for deterministic startup.
        let leading = urls[0]
        let ranked = Array(urls.dropFirst()).enumerated().sorted { lhs, rhs in
            let leftScore = score(url: lhs.element, preference: preference)
            let rightScore = score(url: rhs.element, preference: preference)
            if leftScore == rightScore {
                return lhs.offset < rhs.offset
            }
            return leftScore < rightScore
        }
        return [leading] + ranked.map(\.element)
    }

    static func recordSuccess(url: URL, for contentType: ContentType) {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) else { return }
        let ext = url.pathExtension.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let preference = Preference(scheme: scheme, fileExtension: ext.isEmpty ? nil : ext)
        updateStorage { storage in
            let key = namespacedKey(for: contentType)
            storage[key] = preference
            if storage.count > maxStoredEntries {
                let overflow = storage.count - maxStoredEntries
                for keyToDrop in storage.keys.sorted().prefix(overflow) {
                    storage.removeValue(forKey: keyToDrop)
                }
            }
        }
    }

    static func clear(sessionFingerprint: String) {
        let fingerprint = normalizedSessionFingerprint(sessionFingerprint)
        guard fingerprint != "anonymous" else { return }
        updateStorage { storage in
            storage = storage.filter { !$0.key.hasPrefix("\(fingerprint)|") }
        }
    }

    private static func preference(for contentType: ContentType) -> Preference? {
        let key = namespacedKey(for: contentType)
        return loadStorage()[key]
    }

    private static func score(url: URL, preference: Preference) -> Int {
        let scheme = url.scheme?.lowercased() ?? ""
        let ext = url.pathExtension.lowercased()
        let hasExtMatch = preference.fileExtension.map { $0 == ext } ?? false
        if scheme == preference.scheme, hasExtMatch {
            return 0
        }
        if scheme == preference.scheme {
            return 1
        }
        if hasExtMatch {
            return 2
        }
        return 3
    }

    private static func namespacedKey(for contentType: ContentType) -> String {
        let fingerprint = normalizedSessionFingerprint(APIClient.shared.sessionFingerprint)
        return "\(fingerprint)|\(contentType.rawValue)"
    }

    /// Seed cache from server's `allowed_output_formats` at login.
    /// If the server only supports HLS (m3u8), pre-populate VOD/series preference
    /// so the first movie already skips unsupported formats.
    static func seedFromServerFormats(_ formats: [String]?) {
        guard let formats, !formats.isEmpty else { return }
        let normalized = formats.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

        // If server supports m3u8 but NOT mp4/mkv, seed HLS as preferred for VOD/series.
        let hasHLS = normalized.contains("m3u8") || normalized.contains("hls")
        let hasMP4 = normalized.contains("mp4")
        guard hasHLS else { return }

        // Only seed if no existing preference — don't override a real playback result.
        for contentType in [ContentType.vod, .series] {
            if preference(for: contentType) == nil {
                let ext = hasMP4 ? nil : "m3u8"
                let pref = Preference(scheme: "http", fileExtension: ext)
                updateStorage { storage in
                    storage[namespacedKey(for: contentType)] = pref
                }
            }
        }
    }

    private static func normalizedSessionFingerprint(_ raw: String) -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "anonymous" : value
    }

    private static func loadStorage() -> [String: Preference] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([String: Preference].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private static func updateStorage(_ mutation: (inout [String: Preference]) -> Void) {
        var storage = loadStorage()
        mutation(&storage)
        if let data = try? JSONEncoder().encode(storage) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}

public actor PlaybackResolver {
    public static let shared = PlaybackResolver()

    private let minimumContentLength: Int64
    private let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
    private let probeDelegate: PlaybackResolverProbeDelegate
    private let session: URLSession

    init(
        configuration: URLSessionConfiguration = .ephemeral,
        minimumContentLength: Int64 = 100 * 1024
    ) {
        let delegate = PlaybackResolverProbeDelegate()
        self.minimumContentLength = minimumContentLength
        self.probeDelegate = delegate
        self.session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    public func resolve(candidates: [URL]) async -> [URL] {
        guard !candidates.isEmpty else { return [] }

        let probeCandidates = candidates.filter { Self.shouldProbe($0) }

        guard !probeCandidates.isEmpty else {
            AppLogger.player.info("resolveCandidates skipped - no probeable candidates")
            return candidates
        }

        // Race all candidates in parallel — first successful probe wins.
        let winner = await withTaskGroup(of: URL?.self, returning: URL?.self) { group in
            for candidate in probeCandidates {
                group.addTask { await self.resolveDirectURL(candidate) }
            }
            for await result in group {
                if let url = result {
                    group.cancelAll()
                    return url
                }
            }
            return nil
        }

        if let winner {
            return Self.mergedCandidates(resolvedURL: winner, originalCandidates: candidates)
        }

        AppLogger.player.info("resolveCandidates fallback - using original candidates")
        return candidates
    }

    private func resolveDirectURL(_ url: URL) async -> URL? {
        let isHLS = Self.isHLSExtension(url)
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 10.0

        do {
            let response = try await probeDelegate.probe(request: request, using: session)
            let statusCode = response.statusCode
            let contentType = response.mimeType ?? response.value(forHTTPHeaderField: "Content-Type") ?? "unknown"
            let contentLength = Self.resolvedContentLength(from: response) ?? 0

            guard statusCode == 200 || statusCode == 206 else {
                AppLogger.player.info("resolvedDirectURL rejected status=\(statusCode) url=\(url.absoluteString, privacy: .public)")
                return nil
            }

            guard Self.isSupportedVideoContentType(contentType) || (isHLS && Self.isHLSContentType(contentType)) else {
                AppLogger.player.info("resolvedDirectURL rejected contentType=\(contentType, privacy: .public) url=\(url.absoluteString, privacy: .public)")
                return nil
            }

            // HLS playlists are small text — skip content-length check for them.
            if !isHLS {
                guard contentLength >= minimumContentLength else {
                    AppLogger.player.info("resolvedDirectURL rejected contentLength=\(contentLength) url=\(url.absoluteString, privacy: .public)")
                    return nil
                }
            }

            let finalURL = response.url ?? url
            AppLogger.player.info(
                "resolvedDirectURL success original=\(url.absoluteString, privacy: .public) finalURL=\(finalURL.absoluteString, privacy: .public) status=\(statusCode) contentType=\(contentType, privacy: .public) contentLength=\(contentLength)"
            )
            return finalURL
        } catch {
            AppLogger.player.error("resolvedDirectURL failed url=\(url.absoluteString, privacy: .public) error=\(String(describing: error), privacy: .public)")
            return nil
        }
    }

    private static func shouldProbe(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ["mp4", "mkv", "avi", "ts", "m3u8"].contains(ext) || ext.isEmpty
    }

    private static func isHLSExtension(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "m3u8"
    }

    private static func isHLSContentType(_ rawValue: String) -> Bool {
        let normalized = rawValue
            .split(separator: ";", maxSplits: 1)
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
        return normalized == "application/vnd.apple.mpegurl"
            || normalized == "application/x-mpegurl"
            || normalized == "audio/mpegurl"
            || normalized == "audio/x-mpegurl"
    }

    private static func mergedCandidates(resolvedURL: URL, originalCandidates: [URL]) -> [URL] {
        var merged: [URL] = []

        func appendIfUnique(_ url: URL) {
            guard !merged.contains(where: { $0.absoluteString == url.absoluteString }) else { return }
            merged.append(url)
        }

        appendIfUnique(resolvedURL)
        for candidate in originalCandidates {
            appendIfUnique(candidate)
        }
        return merged
    }

    private static func isSupportedVideoContentType(_ rawValue: String) -> Bool {
        let normalized = rawValue
            .split(separator: ";", maxSplits: 1)
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
        return normalized.hasPrefix("video/") || normalized == "application/octet-stream"
    }

    private static func resolvedContentLength(from response: HTTPURLResponse) -> Int64? {
        let expectedLength = response.expectedContentLength
        if expectedLength > 0 {
            return expectedLength
        }

        if let contentLengthHeader = response.value(forHTTPHeaderField: "Content-Length"),
           let contentLength = Int64(contentLengthHeader),
           contentLength > 0 {
            return contentLength
        }

        if let contentRange = response.value(forHTTPHeaderField: "Content-Range") {
            return parsedContentLength(fromContentRange: contentRange)
        }

        return nil
    }

    private static func parsedContentLength(fromContentRange rawValue: String) -> Int64? {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let slashIndex = trimmed.lastIndex(of: "/") else { return nil }
        let totalLength = trimmed[trimmed.index(after: slashIndex)...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard totalLength != "*", let value = Int64(totalLength), value > 0 else { return nil }
        return value
    }
}

private enum PlaybackResolverProbeError: Error {
    case invalidResponse
}

private final class PlaybackResolverProbeDelegate: NSObject, URLSessionDataDelegate, URLSessionTaskDelegate {
    private let lock = NSLock()
    private var continuations: [Int: CheckedContinuation<HTTPURLResponse, Error>] = [:]

    func probe(request: URLRequest, using session: URLSession) async throws -> HTTPURLResponse {
        let task = session.dataTask(with: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                lock.lock()
                continuations[task.taskIdentifier] = continuation
                lock.unlock()
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let httpResponse = response as? HTTPURLResponse else {
            finish(taskID: dataTask.taskIdentifier, result: .failure(PlaybackResolverProbeError.invalidResponse))
            completionHandler(.cancel)
            return
        }

        finish(taskID: dataTask.taskIdentifier, result: .success(httpResponse))
        completionHandler(.cancel)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        finish(taskID: task.taskIdentifier, result: .failure(error))
    }

    private func finish(taskID: Int, result: Result<HTTPURLResponse, Error>) {
        lock.lock()
        let continuation = continuations.removeValue(forKey: taskID)
        lock.unlock()

        guard let continuation else { return }
        switch result {
        case .success(let response):
            continuation.resume(returning: response)
        case .failure(let error):
            continuation.resume(throwing: error)
        }
    }
}
