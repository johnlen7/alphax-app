import XCTest
import AVFoundation
@testable import AlphaXPlayer

private final class PlaybackResolverURLProtocol: URLProtocol {
    enum Stub {
        case redirect(URL)
        case response(url: URL? = nil, statusCode: Int, headers: [String: String], body: Data = Data())
        case error(Error)
    }

    private static let lock = NSLock()
    private static var handler: ((URLRequest) throws -> Stub)?

    static func setHandler(_ newHandler: @escaping (URLRequest) throws -> Stub) {
        lock.lock()
        handler = newHandler
        lock.unlock()
    }

    static func reset() {
        lock.lock()
        handler = nil
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        PlaybackResolverURLProtocol.lock.lock()
        let handler = PlaybackResolverURLProtocol.handler
        PlaybackResolverURLProtocol.lock.unlock()

        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        do {
            switch try handler(request) {
            case .redirect(let location):
                guard let requestURL = request.url,
                      let response = HTTPURLResponse(
                        url: requestURL,
                        statusCode: 302,
                        httpVersion: nil,
                        headerFields: ["Location": location.absoluteString]
                      ) else {
                    client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                    return
                }
                client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: location), redirectResponse: response)
            case .response(let responseURL, let statusCode, let headers, let body):
                guard let url = responseURL ?? request.url,
                      let response = HTTPURLResponse(
                        url: url,
                        statusCode: statusCode,
                        httpVersion: nil,
                        headerFields: headers
                      ) else {
                    client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                    return
                }
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                if !body.isEmpty {
                    client?.urlProtocol(self, didLoad: body)
                }
                client?.urlProtocolDidFinishLoading(self)
            case .error(let error):
                client?.urlProtocol(self, didFailWithError: error)
            }
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class StreamPlayerTests: XCTestCase {
    override func tearDown() {
        APIClient.shared.clearSession()
        UserDefaults.standard.removeObject(forKey: AppSettingsStore.Keys.playbackMode)
        UserDefaults.standard.removeObject(forKey: AppSettingsStore.Keys.streamFormat)
        PlaybackResolverURLProtocol.reset()
        super.tearDown()
    }

    func testLiveURLEncodesCredentials() {
        APIClient.shared.configureSession(
            baseURL: "https://example.com/player_api.php",
            username: "user+name@test",
            password: "p@ss word/#?"
        )

        let url = StreamPlayer.liveURL(streamId: 101)
        let components = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }

        XCTAssertNotNil(url)
        XCTAssertEqual(url?.host, "example.com")
        XCTAssertEqual(components?.percentEncodedPath, "/live/user%2Bname%40test/p%40ss%20word%2F%23%3F/101.m3u8")
    }

    func testVodURLUsesProvidedContainerExtension() {
        APIClient.shared.configureSession(
            baseURL: "https://example.com/player_api.php",
            username: "user",
            password: "pass"
        )

        let url = StreamPlayer.vodURL(streamId: 50, containerExtension: "mkv")

        XCTAssertEqual(url?.absoluteString, "https://example.com/movie/user/pass/50.mkv")
    }

    func testVodPlaybackURLsSkipHTTPSForHTTPProvider() {
        APIClient.shared.configureSession(
            baseURL: "http://example.com/player_api.php",
            username: "user",
            password: "pass"
        )
        UserDefaults.standard.set(PlaybackModePreference.automatic.rawValue, forKey: AppSettingsStore.Keys.playbackMode)
        UserDefaults.standard.set(StreamFormatPreference.automatic.rawValue, forKey: AppSettingsStore.Keys.streamFormat)

        let urls = StreamPlayer.vodPlaybackURLs(streamId: 50, containerExtension: "mkv")

        // HTTP provider: no scheme variants generated for VOD.
        // Deterministic VOD fallback order is conservative: [mkv, m3u8, mp4]
        // (TS is only added when provider explicitly hints TS for VOD).
        XCTAssertEqual(urls.count, 3)
        XCTAssertEqual(urls[0].absoluteString, "http://example.com/movie/user/pass/50.mkv")
        XCTAssertEqual(urls[1].absoluteString, "http://example.com/movie/user/pass/50.m3u8")
        XCTAssertEqual(urls[2].absoluteString, "http://example.com/movie/user/pass/50.mp4")
    }

    func testDirectSourceComesBeforeCanonicalCandidates() {
        APIClient.shared.configureSession(
            baseURL: "https://example.com/player_api.php",
            username: "user",
            password: "pass"
        )
        UserDefaults.standard.set(PlaybackModePreference.automatic.rawValue, forKey: AppSettingsStore.Keys.playbackMode)
        UserDefaults.standard.set(StreamFormatPreference.ts.rawValue, forKey: AppSettingsStore.Keys.streamFormat)

        let urls = StreamPlayer.livePlaybackURLs(
            streamId: 99,
            containerExtension: "ts",
            directSource: "http://cdn.example.com/live/custom/99.ts"
        )

        // Direct source (HTTP) comes first — no HTTPS variant for HTTP URLs.
        // Live fallback generates m3u8 before ts for the direct source host.
        XCTAssertTrue(urls.first?.host == "cdn.example.com", "Direct source host should come first")
        // Canonical (HTTPS base) URLs come after all direct source candidates
        let canonicalURLs = urls.filter { $0.host == "example.com" }
        XCTAssertFalse(canonicalURLs.isEmpty, "Canonical URLs should be present")
        let firstCanonicalIndex = urls.firstIndex(where: { $0.host == "example.com" }) ?? 0
        let lastDirectIndex = urls.lastIndex(where: { $0.host == "cdn.example.com" }) ?? 0
        XCTAssertTrue(firstCanonicalIndex > lastDirectIndex, "All direct source URLs before canonical")
    }

    func testVodDirectSourceUsesExactURLBeforeFallbackMutations() {
        APIClient.shared.configureSession(
            baseURL: "https://example.com/player_api.php",
            username: "user",
            password: "pass"
        )
        UserDefaults.standard.set(PlaybackModePreference.automatic.rawValue, forKey: AppSettingsStore.Keys.playbackMode)
        UserDefaults.standard.set(StreamFormatPreference.automatic.rawValue, forKey: AppSettingsStore.Keys.streamFormat)

        let direct = "https://cdn.example.com/path/file.mp4?token=abc"
        let urls = StreamPlayer.vodPlaybackURLs(
            streamId: 123,
            containerExtension: "mp4",
            directSource: direct
        )

        XCTAssertFalse(urls.isEmpty)
        XCTAssertEqual(urls.first?.absoluteString, direct, "direct_source must be attempted as-is first")
        XCTAssertTrue(urls.contains(where: { $0.host == "example.com" }), "Canonical fallback must remain available")
    }

    func testVodHTTPSDirectSourceDoesNotGenerateHTTPDowngradeCandidate() {
        APIClient.shared.configureSession(
            baseURL: "https://example.com/player_api.php",
            username: "user",
            password: "pass"
        )
        UserDefaults.standard.set(PlaybackModePreference.automatic.rawValue, forKey: AppSettingsStore.Keys.playbackMode)
        UserDefaults.standard.set(StreamFormatPreference.automatic.rawValue, forKey: AppSettingsStore.Keys.streamFormat)

        let urls = StreamPlayer.vodPlaybackURLs(
            streamId: 200,
            containerExtension: "mp4",
            directSource: "https://cdn.example.com/media/200.mp4"
        )
        XCTAssertFalse(urls.contains(where: { $0.absoluteString.hasPrefix("http://cdn.example.com/media/200") }))
    }

    func testLivePlaybackURLsUsesOnlyHlsAndTsFallbacks() {
        APIClient.shared.configureSession(
            baseURL: "http://example.com/player_api.php",
            username: "user",
            password: "pass"
        )
        UserDefaults.standard.set(PlaybackModePreference.automatic.rawValue, forKey: AppSettingsStore.Keys.playbackMode)
        UserDefaults.standard.set(StreamFormatPreference.automatic.rawValue, forKey: AppSettingsStore.Keys.streamFormat)

        let urls = StreamPlayer.livePlaybackURLs(streamId: 77, containerExtension: "m3u8", directSource: nil)

        // Live may include scheme variants, but only m3u8/ts containers.
        XCTAssertEqual(urls.count, 4)
        XCTAssertEqual(urls[0].absoluteString, "http://example.com/live/user/pass/77.m3u8")
        XCTAssertEqual(urls[1].absoluteString, "https://example.com/live/user/pass/77.m3u8")
        XCTAssertFalse(urls.contains(where: { $0.pathExtension.lowercased() == "mp4" || $0.pathExtension.lowercased() == "mkv" }))
    }

    func testLivePlaybackURLsStillPrioritizesM3U8InAutomaticModeWhenProviderPrefersTS() {
        APIClient.shared.configureSession(
            baseURL: "http://example.com/player_api.php",
            username: "user",
            password: "pass"
        )
        UserDefaults.standard.set(PlaybackModePreference.automatic.rawValue, forKey: AppSettingsStore.Keys.playbackMode)
        UserDefaults.standard.set(StreamFormatPreference.ts.rawValue, forKey: AppSettingsStore.Keys.streamFormat)

        let urls = StreamPlayer.livePlaybackURLs(streamId: 88, containerExtension: "ts", directSource: nil)

        // M3U8 still comes first for live. Scheme variants may follow.
        XCTAssertEqual(urls.count, 4)
        XCTAssertEqual(urls[0].absoluteString, "http://example.com/live/user/pass/88.m3u8")
        XCTAssertEqual(urls[1].absoluteString, "https://example.com/live/user/pass/88.m3u8")
    }

    func testImageSanitizerLimitsCandidatesAndAvoidsExternalFallbackHosts() {
        let candidates = AlphaXImageURLSanitizer.candidateURLs(from: URL(string: "http://logos.example.com/channel/logo.png"))

        XCTAssertEqual(candidates.count, 2)
        XCTAssertEqual(candidates[0].absoluteString, "http://logos.example.com/channel/logo.png")
        XCTAssertEqual(candidates[1].absoluteString, "https://logos.example.com/channel/logo.png")
        XCTAssertFalse(candidates.contains(where: { $0.host == "epg.svrtv.xyz" }))
    }

    func testImageSanitizerBlocksKnownBrokenHosts() {
        let first = AlphaXImageURLSanitizer.candidateURLs(from: URL(string: "https://gstaticontent.com/images/logo.jpg"))
        XCTAssertTrue(first.isEmpty)

        let second = AlphaXImageURLSanitizer.candidateURLs(from: URL(string: "http://fenix7.com/images/poster.jpg"))
        XCTAssertTrue(second.isEmpty)
    }

    func testEpisodeDecodingPrefersEpisodeIdOverGenericId() throws {
        let json = """
        {
          "id": "generic-id",
          "episode_id": "6175584",
          "stream_id": "2222",
          "title": "Episode 1",
          "container_extension": "mp4"
        }
        """.data(using: .utf8)!

        let episode = try JSONDecoder().decode(Episode.self, from: json)
        XCTAssertEqual(episode.id, "6175584")
        XCTAssertEqual(episode.episodeId, "6175584")
        XCTAssertEqual(episode.streamId, "2222")
        XCTAssertEqual(episode.playbackIdentifiers, ["6175584", "2222"])
    }

    func testSeriesFallbackOrderPutsMP4FirstWhenNoContainerExtension() {
        APIClient.shared.configureSession(
            baseURL: "http://example.com/player_api.php",
            username: "user",
            password: "pass"
        )
        UserDefaults.standard.set(PlaybackModePreference.automatic.rawValue, forKey: AppSettingsStore.Keys.playbackMode)
        UserDefaults.standard.set(StreamFormatPreference.automatic.rawValue, forKey: AppSettingsStore.Keys.streamFormat)

        let urls = StreamPlayer.seriesPlaybackURLs(episodeId: "9999", containerExtension: nil, directSource: nil)

        // Without containerExtension, canonical defaults to mp4 then conservative fallbacks.
        XCTAssertFalse(urls.isEmpty)
        XCTAssertEqual(urls[0].pathExtension.lowercased(), "mp4")
        if urls.count > 1 {
            XCTAssertEqual(urls[1].pathExtension.lowercased(), "m3u8")
        }
    }

    func testVODUsesContainerExtensionAsPrimaryWhenStreamFormatIsTS() {
        APIClient.shared.configureSession(
            baseURL: "http://example.com/player_api.php",
            username: "user",
            password: "pass"
        )
        UserDefaults.standard.set(PlaybackModePreference.automatic.rawValue, forKey: AppSettingsStore.Keys.playbackMode)
        UserDefaults.standard.set(StreamFormatPreference.ts.rawValue, forKey: AppSettingsStore.Keys.streamFormat)

        // Even if stream format is ts, VOD must honor the content container as primary.
        let urls = StreamPlayer.vodPlaybackURLs(streamId: 100, containerExtension: "mp4", directSource: nil)

        XCTAssertFalse(urls.isEmpty)
        XCTAssertEqual(urls[0].pathExtension.lowercased(), "mp4", "Container extension should be primary for VOD")
    }

    func testSeriesPlaybackURLsInterleavesMultipleEpisodeIdentifiers() {
        APIClient.shared.configureSession(
            baseURL: "https://example.com/player_api.php",
            username: "user",
            password: "pass"
        )
        UserDefaults.standard.set(PlaybackModePreference.automatic.rawValue, forKey: AppSettingsStore.Keys.playbackMode)
        UserDefaults.standard.set(StreamFormatPreference.automatic.rawValue, forKey: AppSettingsStore.Keys.streamFormat)

        let urls = StreamPlayer.seriesPlaybackURLs(
            episodeIds: ["2222", "6175584"],
            containerExtension: "mp4",
            directSource: nil
        )

        // Series startup is deterministic and conservative:
        // canonical mp4 for each identifier, then interleaved safe fallbacks.
        XCTAssertEqual(urls.count, 6)
        XCTAssertEqual(urls[0].absoluteString, "https://example.com/series/user/pass/2222.mp4")
        XCTAssertEqual(urls[1].absoluteString, "https://example.com/series/user/pass/6175584.mp4")
        XCTAssertEqual(urls[2].absoluteString, "https://example.com/series/user/pass/2222.m3u8")
        XCTAssertEqual(urls[3].absoluteString, "https://example.com/series/user/pass/6175584.m3u8")
        XCTAssertEqual(urls[4].absoluteString, "https://example.com/series/user/pass/2222.mkv")
        XCTAssertEqual(urls[5].absoluteString, "https://example.com/series/user/pass/6175584.mkv")
    }

    func testPlaybackModeIsForcedToAutomaticForStability() {
        UserDefaults.standard.set(PlaybackModePreference.manual.rawValue, forKey: AppSettingsStore.Keys.playbackMode)
        XCTAssertEqual(AppSettingsStore.playbackMode, .automatic)
    }

    func testPlaybackResolverResolvesRedirectChainAndKeepsOriginalCandidatesAsFallback() async {
        let original = URL(string: "http://contrax.top/series/testeapp/testeapp2024/6175584.mp4")!
        let redirect = URL(string: "http://tv5play.xyz/series/8zrVxV6/234263/651641.mp4")!
        let final = URL(string: "http://www-fontedecanais-tv.71gdfa58xyva71.com/series/high-confissoes/167552.mp4?token=abc")!
        let fallback = URL(string: "http://contrax.top/series/testeapp/testeapp2024/6175584.m3u8")!

        PlaybackResolverURLProtocol.setHandler { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertNil(request.value(forHTTPHeaderField: "Range"))
            XCTAssertEqual(
                request.value(forHTTPHeaderField: "User-Agent"),
                "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
            )

            switch request.url {
            case original:
                return .redirect(redirect)
            case redirect:
                return .redirect(final)
            case final:
                return .response(
                    statusCode: 200,
                    headers: [
                        "Content-Type": "video/mp4",
                        "Content-Length": "384721159"
                    ]
                )
            default:
                XCTFail("Unexpected request: \(request.url?.absoluteString ?? "nil")")
                return .error(URLError(.badURL))
            }
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlaybackResolverURLProtocol.self]
        let resolver = PlaybackResolver(configuration: configuration)

        let resolved = await resolver.resolve(candidates: [original, fallback])

        XCTAssertEqual(resolved.first, final)
        XCTAssertEqual(resolved.dropFirst().map(\.absoluteString), [original.absoluteString, fallback.absoluteString])
    }

    func testPlaybackResolverAcceptsContentRangeWhenContentLengthIsMissing() async {
        let original = URL(string: "http://contrax.top/movie/user/pass/50.mp4")!
        let final = URL(string: "http://cdn.example.com/movie/50.mp4?token=xyz")!

        PlaybackResolverURLProtocol.setHandler { request in
            switch request.url {
            case original:
                return .redirect(final)
            case final:
                return .response(
                    statusCode: 200,
                    headers: [
                        "Content-Type": "video/mp4",
                        "Content-Range": "bytes 0-102399/384721159"
                    ]
                )
            default:
                XCTFail("Unexpected request: \(request.url?.absoluteString ?? "nil")")
                return .error(URLError(.badURL))
            }
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlaybackResolverURLProtocol.self]
        let resolver = PlaybackResolver(configuration: configuration)

        let resolved = await resolver.resolve(candidates: [original])

        XCTAssertEqual(resolved, [final, original])
    }

    func testPlaybackResolverRejectsInvalidContentLengthAndFallsBackToOriginalCandidates() async {
        let original = URL(string: "http://contrax.top/movie/user/pass/50.mp4")!
        let fallback = URL(string: "http://contrax.top/movie/user/pass/50.m3u8")!

        PlaybackResolverURLProtocol.setHandler { request in
            switch request.url {
            case original:
                return .response(
                    statusCode: 200,
                    headers: [
                        "Content-Type": "video/mp4",
                        "Content-Length": "4096"
                    ]
                )
            default:
                XCTFail("Unexpected request: \(request.url?.absoluteString ?? "nil")")
                return .error(URLError(.badURL))
            }
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlaybackResolverURLProtocol.self]
        let resolver = PlaybackResolver(configuration: configuration)

        let resolved = await resolver.resolve(candidates: [original, fallback])

        XCTAssertEqual(resolved.map(\.absoluteString), [original.absoluteString, fallback.absoluteString])
    }

    func testPlaybackResolverRejectsNonVideoContentTypeAndFallsBackToOriginalCandidates() async {
        let original = URL(string: "http://contrax.top/movie/user/pass/50.mp4")!
        let fallback = URL(string: "http://contrax.top/movie/user/pass/50.mkv")!

        PlaybackResolverURLProtocol.setHandler { request in
            switch request.url {
            case original:
                return .response(
                    statusCode: 200,
                    headers: [
                        "Content-Type": "text/html",
                        "Content-Length": "384721159"
                    ]
                )
            case fallback:
                return .response(
                    statusCode: 200,
                    headers: [
                        "Content-Type": "application/octet-stream",
                        "Content-Length": "384721159"
                    ]
                )
            default:
                XCTFail("Unexpected request: \(request.url?.absoluteString ?? "nil")")
                return .error(URLError(.badURL))
            }
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlaybackResolverURLProtocol.self]
        let resolver = PlaybackResolver(configuration: configuration)

        let resolved = await resolver.resolve(candidates: [original, fallback])

        XCTAssertEqual(resolved, [fallback, original])
    }
}

final class PlayerViewModelTests: XCTestCase {
    @MainActor
    func testSeekToZeroIsAllowed() {
        let vm = PlayerViewModel()
        vm.seek(to: 0)
        XCTAssertEqual(vm.debugPendingSeekSeconds, 0)
    }

    func testStartupProfileBudgetsMatchHotfixTargets() {
        XCTAssertEqual(PlaybackStartupProfile.live.startupBudget, 40.0, accuracy: 0.001)
        XCTAssertEqual(PlaybackStartupProfile.live.candidateTimeout, 8.0, accuracy: 0.001)
        XCTAssertEqual(PlaybackStartupProfile.vod.startupBudget, 45.0, accuracy: 0.001)
        XCTAssertEqual(PlaybackStartupProfile.vod.candidateTimeout, 15.0, accuracy: 0.001)
        XCTAssertEqual(PlayerViewModel.debugMaxVodStartupCandidates, 4)

        let vodMP4 = URL(string: "http://example.com/movie/u/p/1.mp4")!
        let vodTS = URL(string: "http://example.com/movie/u/p/1.ts")!
        let vodM3U8 = URL(string: "http://example.com/movie/u/p/1.m3u8")!
        let seriesMP4 = URL(string: "http://example.com/series/u/p/2.mp4")!
        let seriesTS = URL(string: "http://example.com/series/u/p/2.ts")!
        let seriesM3U8 = URL(string: "http://example.com/series/u/p/2.m3u8")!

        XCTAssertEqual(
            PlayerViewModel.debugCandidateTimeout(for: vodMP4, startupProfile: .vod),
            15.0,
            accuracy: 0.001
        )
        XCTAssertEqual(
            PlayerViewModel.debugCandidateTimeout(for: vodTS, startupProfile: .vod),
            15.0,
            accuracy: 0.001
        )
        XCTAssertEqual(
            PlayerViewModel.debugCandidateTimeout(for: vodM3U8, startupProfile: .vod),
            15.0,
            accuracy: 0.001
        )
        XCTAssertEqual(
            PlayerViewModel.debugCandidateTimeout(for: seriesMP4, startupProfile: .vod),
            15.0,
            accuracy: 0.001
        )
        XCTAssertEqual(
            PlayerViewModel.debugCandidateTimeout(for: seriesTS, startupProfile: .vod),
            15.0,
            accuracy: 0.001
        )
        XCTAssertEqual(
            PlayerViewModel.debugCandidateTimeout(for: seriesM3U8, startupProfile: .vod),
            15.0,
            accuracy: 0.001
        )
    }

    func testClassifyPlaybackFailureForCriticalNetworkCodes() {
        let certError = NSError(domain: NSURLErrorDomain, code: NSURLErrorServerCertificateUntrusted)
        let timeoutError = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)

        XCTAssertEqual(
            PlayerViewModel.classifyPlaybackFailure(certError),
            .criticalNetwork(code: NSURLErrorServerCertificateUntrusted)
        )
        XCTAssertEqual(
            PlayerViewModel.classifyPlaybackFailure(timeoutError),
            .criticalNetwork(code: NSURLErrorTimedOut)
        )
    }

    func testClassifyPlaybackFailureForNonCriticalNetworkCodes() {
        let badResponse = NSError(domain: NSURLErrorDomain, code: NSURLErrorBadServerResponse)

        XCTAssertEqual(
            PlayerViewModel.classifyPlaybackFailure(badResponse),
            .network(code: NSURLErrorBadServerResponse)
        )
    }

    func testFailureCategoryMapsAVFoundation11800WithUnderlying1022ToATSBlocked() {
        let atsUnderlying = NSError(
            domain: NSOSStatusErrorDomain,
            code: NSURLErrorAppTransportSecurityRequiresSecureConnection
        )
        let avFoundationWrapper = NSError(
            domain: AVFoundationErrorDomain,
            code: -11800,
            userInfo: [NSUnderlyingErrorKey: atsUnderlying]
        )

        XCTAssertEqual(
            PlayerViewModel.debugFailureCategory(
                reason: .media(code: -11800),
                error: avFoundationWrapper
            ),
            .insecureTransportBlocked
        )
    }

    func testFailureCategoryMapsAVFoundation11850WithUnderlying12939ToUnsupportedFormat() {
        let mediaServerUnderlying = NSError(
            domain: NSOSStatusErrorDomain,
            code: -12939
        )
        let avFoundationWrapper = NSError(
            domain: AVFoundationErrorDomain,
            code: -11850,
            userInfo: [NSUnderlyingErrorKey: mediaServerUnderlying]
        )

        XCTAssertEqual(
            PlayerViewModel.debugFailureCategory(
                reason: .media(code: -11850),
                error: avFoundationWrapper
            ),
            .unsupportedFormat
        )
    }

    func testPlaybackFailureReasonImmediateFailoverFlags() {
        XCTAssertTrue(PlaybackFailureReason.timeout.shouldFailoverImmediately)
        XCTAssertTrue(PlaybackFailureReason.criticalNetwork(code: NSURLErrorCannotFindHost).shouldFailoverImmediately)
        XCTAssertFalse(PlaybackFailureReason.network(code: NSURLErrorBadServerResponse).shouldFailoverImmediately)
        XCTAssertFalse(PlaybackFailureReason.startupBudgetExceeded.shouldFailoverImmediately)

        XCTAssertEqual(
            VideoPlayerView.resolveControlsMode(isLive: true, playerPreference: .native),
            .alphaX
        )
        XCTAssertEqual(
            VideoPlayerView.resolveControlsMode(isLive: true, playerPreference: .alphaX),
            .alphaX
        )
        XCTAssertEqual(
            VideoPlayerView.resolveControlsMode(isLive: false, playerPreference: .native),
            .native
        )
        XCTAssertEqual(
            VideoPlayerView.resolveControlsMode(isLive: false, playerPreference: .alphaX),
            .alphaX
        )
    }

    func testRecoveryDelayScheduleCyclesAsExpected() {
        XCTAssertEqual(PlayerViewModel.recoveryWindowDuration, 25.0, accuracy: 0.001)
        XCTAssertEqual(PlayerViewModel.recoveryDelay(forAttempt: 1), 0.6, accuracy: 0.001)
        XCTAssertEqual(PlayerViewModel.recoveryDelay(forAttempt: 2), 1.2, accuracy: 0.001)
        XCTAssertEqual(PlayerViewModel.recoveryDelay(forAttempt: 3), 2.4, accuracy: 0.001)
        XCTAssertEqual(PlayerViewModel.recoveryDelay(forAttempt: 4), 4.0, accuracy: 0.001)
        XCTAssertEqual(PlayerViewModel.recoveryDelay(forAttempt: 5), 0.6, accuracy: 0.001)
    }

    func testStallRecoveryCleanupPrunesOldTimestampsAndEnforcesLimit() {
        let now = Date()
        let recentA = now.addingTimeInterval(-10)
        let recentB = now.addingTimeInterval(-20)
        let old = now.addingTimeInterval(-90)

        let cleanup = PlayerViewModel.stallRecoveryCleanup(
            timestamps: [recentA, recentB, old],
            now: now,
            window: 60
        )
        XCTAssertEqual(cleanup.timestamps.count, 2)
        XCTAssertFalse(cleanup.canRecover, "Two recoveries in the active window should hit the limit")
    }

}

final class NetworkMonitorTests: XCTestCase {
    func testTransitionEventInitialAndRestoreFlow() {
        let now = Date()
        let initial = NetworkMonitor.transitionEvent(previous: nil, current: false, now: now)
        XCTAssertEqual(initial, .initial(isConnected: false, timestamp: now))

        let offline = NetworkMonitor.transitionEvent(previous: true, current: false, now: now)
        XCTAssertEqual(offline, .offline(timestamp: now))

        let online = NetworkMonitor.transitionEvent(previous: false, current: true, now: now)
        XCTAssertEqual(online, .onlineRestored(timestamp: now))
    }
}

// MARK: - EPG Tests

final class EpgTests: XCTestCase {

    // MARK: - EpgProgramme decoding

    func testEpgDecodeBase64Title() throws {
        // "Jornal Nacional" base64-encoded
        let base64Title = "Sm9ybmFsIE5hY2lvbmFs"
        let json = """
        {
          "id": "epg-1",
          "title": "\(base64Title)",
          "start": "2026-01-01 20:00:00",
          "end": "2026-01-01 21:00:00"
        }
        """.data(using: .utf8)!

        let programme = try JSONDecoder().decode(EpgProgramme.self, from: json)
        XCTAssertEqual(programme.title, "Jornal Nacional")
    }

    func testEpgEmptyResponseHandled() throws {
        // Empty epg_listings envelope — should decode as empty array without throwing.
        let json = #"{"epg_listings":[]}"#.data(using: .utf8)!

        // The model is a plain array, so wrap decode in LossyArray via the existing decoder path.
        // Just decode as [EpgProgramme] directly from the wrapper.
        struct Wrapper: Decodable {
            let epgListings: [EpgProgramme]
            enum CodingKeys: String, CodingKey { case epgListings = "epg_listings" }
        }
        let wrapper = try JSONDecoder().decode(Wrapper.self, from: json)
        XCTAssertTrue(wrapper.epgListings.isEmpty)
    }

    func testEpgDecodeWithStartTimestampFallback() throws {
        // start is missing/invalid but start_timestamp is a valid Unix epoch.
        let ts = 1_735_732_800 // 2026-01-01 12:00:00 UTC
        let json = """
        {
          "id": "epg-ts",
          "title": "Notícias",
          "start": "",
          "start_timestamp": "\(ts)",
          "end_timestamp": "\(ts + 3600)"
        }
        """.data(using: .utf8)!

        let programme = try JSONDecoder().decode(EpgProgramme.self, from: json)
        XCTAssertEqual(programme.title, "Notícias")
        XCTAssertNil(programme.start.flatMap { $0.isEmpty ? nil : $0 })
        // startTimestamp should be preserved for caller fallback logic
        XCTAssertEqual(programme.startTimestamp, "\(ts)")
    }

    func testEpgStartFieldWithUnixTimestampParsed() throws {
        // Some providers put the Unix timestamp directly in the start field.
        let ts: TimeInterval = 1_735_732_800
        let json = """
        {
          "id": "epg-unix",
          "title": "Esportes",
          "start": "\(Int(ts))"
        }
        """.data(using: .utf8)!

        let programme = try JSONDecoder().decode(EpgProgramme.self, from: json)
        XCTAssertEqual(programme.start, "\(Int(ts))")
        // Validate that the raw value is parseable as TimeInterval (EPGView uses this path)
        XCTAssertNotNil(TimeInterval(programme.start ?? ""))
        XCTAssertEqual(Date(timeIntervalSince1970: ts).timeIntervalSince1970, ts, accuracy: 1)
    }

    func testEpgDecodeEpgListingsDictEnvelope() throws {
        // Real DNS format: {"epg_listings": [{...}, {...}]}
        let json = """
        {
          "epg_listings": [
            {
              "id": "e1",
              "title": "RGlhIGUgTm9pdGU=",
              "start": "2026-01-01 08:00:00",
              "end": "2026-01-01 09:00:00",
              "channel_id": "BR.GLOBO"
            },
            {
              "id": "e2",
              "title": "Sm9ybmFsIE5hY2lvbmFs",
              "start": "2026-01-01 20:00:00",
              "channel_id": "BR.GLOBO"
            }
          ]
        }
        """.data(using: .utf8)!

        // Simulate getLossyArray envelope decoding (EnvelopeArray<EpgProgramme>)
        struct Envelope: Decodable {
            let epgListings: [EpgProgramme]
            enum CodingKeys: String, CodingKey { case epgListings = "epg_listings" }
        }
        let envelope = try JSONDecoder().decode(Envelope.self, from: json)
        XCTAssertEqual(envelope.epgListings.count, 2)
        XCTAssertEqual(envelope.epgListings[0].title, "Dia e Noite")
        XCTAssertEqual(envelope.epgListings[1].title, "Jornal Nacional")
    }

    // MARK: - LiveTVViewModel EPG integration

    @MainActor
    func testSelectStreamLoadsEpgAndClearsOnChannelChange() async throws {
        APIClient.shared.configureSession(
            baseURL: "https://example.com/player_api.php",
            username: "u",
            password: "p"
        )
        defer { APIClient.shared.clearSession() }

        let vm = LiveTVViewModel()
        vm.epgLoader = { _, _ in
            let json = """
            [{"id":"e1","title":"Sm9ybmFsIE5hY2lvbmFs","start":"2026-01-01 20:00:00"}]
            """.data(using: .utf8)!
            return try JSONDecoder().decode([EpgProgramme].self, from: json)
        }

        let stream = try JSONDecoder().decode(
            LiveStream.self,
            from: #"{"stream_id":1,"name":"Globo"}"#.data(using: .utf8)!
        )
        vm.streams = [stream]

        vm.selectStream(stream)

        // Give async EPG task time to complete
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertFalse(vm.epg.isEmpty, "EPG should be populated after selectStream")
        XCTAssertEqual(vm.epg.first?.title, "Jornal Nacional")

        // Selecting a new stream must clear EPG immediately (before async load)
        let stream2 = try JSONDecoder().decode(
            LiveStream.self,
            from: #"{"stream_id":2,"name":"Record"}"#.data(using: .utf8)!
        )
        vm.streams.append(stream2)
        vm.epgLoader = { _, _ in [] } // no EPG for channel 2
        vm.selectStream(stream2)
        XCTAssertTrue(vm.epg.isEmpty, "EPG must be cleared immediately when channel changes")
    }

    @MainActor
    func testEpgTimeoutDoesNotBlockNavigation() async throws {
        APIClient.shared.configureSession(
            baseURL: "https://example.com/player_api.php",
            username: "u",
            password: "p"
        )
        defer { APIClient.shared.clearSession() }

        let vm = LiveTVViewModel()
        // Simulate a slow EPG provider (won't complete within our 8s timeout)
        vm.epgLoader = { _, _ in
            try await Task.sleep(nanoseconds: 30_000_000_000) // 30s — well beyond timeout
            return []
        }

        let stream = try JSONDecoder().decode(
            LiveStream.self,
            from: #"{"stream_id":10,"name":"Lento"}"#.data(using: .utf8)!
        )
        vm.streams = [stream]

        let start = Date()
        vm.selectStream(stream)
        // selectStream must return immediately — EPG loads in background
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertLessThan(elapsed, 0.5, "selectStream must return quickly even with slow EPG")

        // EPG stays empty (timeout hasn't fired yet) — no crash, no UI block
        XCTAssertTrue(vm.epg.isEmpty)
    }

    func testProgressiveVideoCodecProbeDetectsHEVC() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlaybackResolverURLProtocol.self]
        let probe = ProgressiveVideoCodecProbe(configuration: configuration)

        PlaybackResolverURLProtocol.setHandler { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Range"), "bytes=0-4194303")
            let body = Data("....ftypisom....moov....mhev1....mp4a".utf8)
            return .response(
                statusCode: 206,
                headers: [
                    "Content-Type": "video/mp4",
                    "Content-Range": "bytes 0-127/128"
                ],
                body: body
            )
        }

        let detected = await probe.detectCodec(for: URL(string: "https://example.com/movie-hevc.mp4")!, userAgent: "UnitTest")
        XCTAssertEqual(detected, .hevc)
    }

    func testProgressiveVideoCodecProbeDetectsAVC() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlaybackResolverURLProtocol.self]
        let probe = ProgressiveVideoCodecProbe(configuration: configuration)

        PlaybackResolverURLProtocol.setHandler { _ in
            let body = Data("....ftypisom....moov....avc1....mp4a".utf8)
            return .response(
                statusCode: 206,
                headers: [
                    "Content-Type": "video/mp4",
                    "Content-Range": "bytes 0-127/128"
                ],
                body: body
            )
        }

        let detected = await probe.detectCodec(for: URL(string: "https://example.com/movie-avc.mp4")!, userAgent: "UnitTest")
        XCTAssertEqual(detected, .avc)
    }

    func testPreferredVodPreparationModeUsesDirectPlaybackForHEVCFamily() {
        XCTAssertEqual(
            PlayerViewModel.preferredVodPreparationMode(for: .hevc),
            .directNoProxy
        )
        XCTAssertEqual(
            PlayerViewModel.preferredVodPreparationMode(for: .dolbyVision),
            .directNoProxy
        )
    }

    func testPreferredVodPreparationModeKeepsProxyForAVCAndUnknown() {
        XCTAssertEqual(
            PlayerViewModel.preferredVodPreparationMode(for: .avc),
            .proxy
        )
        XCTAssertEqual(
            PlayerViewModel.preferredVodPreparationMode(for: .unknown),
            .proxy
        )
    }

    func testShouldPreferCustomPlayerSurfaceForHEVCFamily() {
        XCTAssertTrue(PlayerViewModel.shouldPreferCustomPlayerSurface(for: .hevc))
        XCTAssertTrue(PlayerViewModel.shouldPreferCustomPlayerSurface(for: .dolbyVision))
        XCTAssertFalse(PlayerViewModel.shouldPreferCustomPlayerSurface(for: .avc))
        XCTAssertFalse(PlayerViewModel.shouldPreferCustomPlayerSurface(for: .unknown))
    }

    func testMissingVideoFramesAfterStartupTriggersFailoverHeuristic() {
        XCTAssertTrue(
            PlayerViewModel.shouldTreatMissingVideoFramesAsFailure(
                isLive: false,
                didReportStartupSuccess: true,
                currentTime: 2.0,
                hasVideoTracks: true,
                didObserveVideoFrame: false
            )
        )
        XCTAssertFalse(
            PlayerViewModel.shouldTreatMissingVideoFramesAsFailure(
                isLive: false,
                didReportStartupSuccess: true,
                currentTime: 2.0,
                hasVideoTracks: true,
                didObserveVideoFrame: true
            )
        )
    }

    func testResolveControlsModeKeepsNativeControlsForVodOnIOSByDefault() {
        XCTAssertEqual(
            VideoPlayerView.resolveControlsMode(
                isLive: false,
                playerPreference: .native,
                forceCustomControls: false
            ),
            .native
        )
        XCTAssertEqual(
            VideoPlayerView.resolveControlsMode(
                isLive: false,
                playerPreference: .alphaX,
                forceCustomControls: false
            ),
            .alphaX
        )
    }

    func testResolveControlsModeUsesCustomOverlayWhenFallbackIsForced() {
        XCTAssertEqual(
            VideoPlayerView.resolveControlsMode(
                isLive: false,
                playerPreference: .native,
                forceCustomControls: true
            ),
            .alphaX
        )
    }

    func testNativeControlsFallbackActivatesOnlyForProblematicVodTimeline() {
        XCTAssertTrue(
            VideoPlayerView.shouldForceAlphaXControlsFallback(
                isLive: false,
                playerPreference: .native,
                playbackDidStart: true,
                currentTime: 1,
                duration: 0
            )
        )
        XCTAssertFalse(
            VideoPlayerView.shouldForceAlphaXControlsFallback(
                isLive: false,
                playerPreference: .native,
                playbackDidStart: true,
                currentTime: 1,
                duration: 5400
            )
        )
    }

    func testTransientErrorLogFailureIsIgnoredWhenPlaybackKeepsAdvancing() {
        XCTAssertTrue(
            PlayerViewModel.shouldIgnoreTransientErrorLogFailure(
                didReportStartupSuccess: true,
                isLive: false,
                lastPlaybackAdvanceAt: nil,
                now: Date(),
                checkpointPosition: 42,
                currentPosition: 43,
                timeControlStatus: .waitingToPlayAtSpecifiedRate,
                likelyToKeepUp: false
            )
        )
    }

    func testTransientErrorLogFailureIsIgnoredWhenPlaybackRemainsStable() {
        XCTAssertTrue(
            PlayerViewModel.shouldIgnoreTransientErrorLogFailure(
                didReportStartupSuccess: true,
                isLive: false,
                lastPlaybackAdvanceAt: nil,
                now: Date(),
                checkpointPosition: 42,
                currentPosition: 42,
                timeControlStatus: .playing,
                likelyToKeepUp: true
            )
        )
    }

    func testTransientErrorLogFailureStillEscalatesWhenPlaybackIsNotStable() {
        XCTAssertFalse(
            PlayerViewModel.shouldIgnoreTransientErrorLogFailure(
                didReportStartupSuccess: true,
                isLive: false,
                lastPlaybackAdvanceAt: Date().addingTimeInterval(-5),
                now: Date(),
                checkpointPosition: 42,
                currentPosition: 42,
                timeControlStatus: .waitingToPlayAtSpecifiedRate,
                likelyToKeepUp: false
            )
        )
    }

    func testTransientErrorLogFailureIsIgnoredWhenAdvanceWasRecent() {
        XCTAssertTrue(
            PlayerViewModel.shouldIgnoreTransientErrorLogFailure(
                didReportStartupSuccess: true,
                isLive: false,
                lastPlaybackAdvanceAt: Date().addingTimeInterval(-1),
                now: Date(),
                checkpointPosition: 42,
                currentPosition: 42,
                timeControlStatus: .paused,
                likelyToKeepUp: false
            )
        )
    }

    func testTransientPlaybackStallFailureIsIgnoredWhenPlaybackKeepsAdvancing() {
        XCTAssertTrue(
            PlayerViewModel.shouldIgnoreTransientPlaybackStallFailure(
                didReportStartupSuccess: true,
                isLive: false,
                lastPlaybackAdvanceAt: nil,
                now: Date(),
                checkpointPosition: 42,
                currentPosition: 43,
                timeControlStatus: .waitingToPlayAtSpecifiedRate,
                likelyToKeepUp: false
            )
        )
    }

    func testTransientPlaybackStallFailureIsIgnoredWhenAdvanceWasRecent() {
        XCTAssertTrue(
            PlayerViewModel.shouldIgnoreTransientPlaybackStallFailure(
                didReportStartupSuccess: true,
                isLive: false,
                lastPlaybackAdvanceAt: Date().addingTimeInterval(-1),
                now: Date(),
                checkpointPosition: 42,
                currentPosition: 42,
                timeControlStatus: .paused,
                likelyToKeepUp: false
            )
        )
    }

    func testTransientPlaybackStallFailureEscalatesWhenPlaybackActuallyStopped() {
        XCTAssertFalse(
            PlayerViewModel.shouldIgnoreTransientPlaybackStallFailure(
                didReportStartupSuccess: true,
                isLive: false,
                lastPlaybackAdvanceAt: Date().addingTimeInterval(-5),
                now: Date(),
                checkpointPosition: 42,
                currentPosition: 42,
                timeControlStatus: .waitingToPlayAtSpecifiedRate,
                likelyToKeepUp: false
            )
        )
    }

    func testTransientFailedToEndFailureIsIgnoredWhenPlaybackKeepsAdvancing() {
        XCTAssertTrue(
            PlayerViewModel.shouldIgnoreTransientFailedToEndFailure(
                didReportStartupSuccess: true,
                isLive: false,
                lastPlaybackAdvanceAt: nil,
                now: Date(),
                checkpointPosition: 42,
                currentPosition: 43,
                timeControlStatus: .waitingToPlayAtSpecifiedRate,
                likelyToKeepUp: false
            )
        )
    }

    func testTransientFailedToEndFailureIsIgnoredWhenAdvanceWasRecent() {
        XCTAssertTrue(
            PlayerViewModel.shouldIgnoreTransientFailedToEndFailure(
                didReportStartupSuccess: true,
                isLive: false,
                lastPlaybackAdvanceAt: Date().addingTimeInterval(-1),
                now: Date(),
                checkpointPosition: 42,
                currentPosition: 42,
                timeControlStatus: .paused,
                likelyToKeepUp: false
            )
        )
    }

    func testTransientFailedToEndFailureEscalatesWhenPlaybackActuallyStopped() {
        XCTAssertFalse(
            PlayerViewModel.shouldIgnoreTransientFailedToEndFailure(
                didReportStartupSuccess: true,
                isLive: false,
                lastPlaybackAdvanceAt: Date().addingTimeInterval(-5),
                now: Date(),
                checkpointPosition: 42,
                currentPosition: 42,
                timeControlStatus: .waitingToPlayAtSpecifiedRate,
                likelyToKeepUp: false
            )
        )
    }
}
