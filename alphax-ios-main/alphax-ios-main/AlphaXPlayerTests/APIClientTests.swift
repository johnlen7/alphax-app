import XCTest
@testable import AlphaXPlayer

final class APIClientTests: XCTestCase {
    override func tearDown() {
        APIClient.shared.clearSession()
        super.tearDown()
    }

    func testConfigureSessionNormalizesBaseURL() {
        APIClient.shared.configureSession(
            baseURL: "https://provider.example.com/",
            username: "u",
            password: "p"
        )

        XCTAssertEqual(APIClient.shared.baseURL, "https://provider.example.com/player_api.php")
        XCTAssertEqual(APIClient.shared.streamBase, "https://provider.example.com")
    }

    func testConfigureSessionKeepsPlayerAPIURL() {
        APIClient.shared.configureSession(
            baseURL: "https://provider.example.com/player_api.php",
            username: "u",
            password: "p"
        )

        XCTAssertEqual(APIClient.shared.baseURL, "https://provider.example.com/player_api.php")
        XCTAssertEqual(APIClient.shared.streamBase, "https://provider.example.com")
    }

    func testSessionFingerprintChangesWithCredentials() {
        APIClient.shared.configureSession(
            baseURL: "https://provider-a.example.com/player_api.php",
            username: "user-a",
            password: "pass-a"
        )
        let first = APIClient.shared.sessionFingerprint

        APIClient.shared.configureSession(
            baseURL: "https://provider-b.example.com/player_api.php",
            username: "user-b",
            password: "pass-b"
        )
        let second = APIClient.shared.sessionFingerprint

        XCTAssertNotEqual(first, second)
    }

    func testSessionFingerprintBecomesAnonymousWhenCleared() {
        APIClient.shared.configureSession(
            baseURL: "https://provider.example.com/player_api.php",
            username: "u",
            password: "p"
        )
        XCTAssertNotEqual(APIClient.shared.sessionFingerprint, "anonymous")

        APIClient.shared.clearSession()
        XCTAssertEqual(APIClient.shared.sessionFingerprint, "anonymous")
    }
}

final class LiveTVViewModelTests: XCTestCase {
    override func tearDown() {
        APIClient.shared.clearSession()
        super.tearDown()
    }

    @MainActor
    func testCacheNamespaceChangesAcrossSessions() {
        APIClient.shared.configureSession(
            baseURL: "https://provider-a.example.com/player_api.php",
            username: "user-a",
            password: "pass-a"
        )
        let vm = LiveTVViewModel()
        vm.debugSyncSessionContextIfNeeded()
        let keyA = vm.debugStreamsCacheKey()

        APIClient.shared.configureSession(
            baseURL: "https://provider-b.example.com/player_api.php",
            username: "user-b",
            password: "pass-b"
        )
        vm.debugSyncSessionContextIfNeeded()
        let keyB = vm.debugStreamsCacheKey()

        XCTAssertNotEqual(keyA, keyB)
    }

    @MainActor
    func testLegacyLiveTVCacheKeysAreRemovedOnFirstSync() {
        let defaults = UserDefaults.standard
        defaults.set(Data([0x01]), forKey: "live_streams_cache_v1")
        defaults.set(1.0, forKey: "live_streams_cache_v1_timestamp")
        defaults.set(Data([0x01]), forKey: "live_categories_cache_v1")
        defaults.set(1.0, forKey: "live_categories_cache_v1_timestamp")
        defaults.set("1", forKey: "live_selected_category_id_v1")

        APIClient.shared.configureSession(
            baseURL: "https://provider.example.com/player_api.php",
            username: "user",
            password: "pass"
        )
        let vm = LiveTVViewModel()
        vm.debugSyncSessionContextIfNeeded()

        XCTAssertNil(defaults.object(forKey: "live_streams_cache_v1"))
        XCTAssertNil(defaults.object(forKey: "live_streams_cache_v1_timestamp"))
        XCTAssertNil(defaults.object(forKey: "live_categories_cache_v1"))
        XCTAssertNil(defaults.object(forKey: "live_categories_cache_v1_timestamp"))
        XCTAssertNil(defaults.object(forKey: "live_selected_category_id_v1"))
    }

    @MainActor
    func testSelectStreamCancelsPreviousEpgTask() async throws {
        APIClient.shared.configureSession(
            baseURL: "https://provider.example.com/player_api.php",
            username: "user",
            password: "pass"
        )
        let vm = LiveTVViewModel()
        let streamA = try makeLiveStream(id: 1001, name: "A")
        let streamB = try makeLiveStream(id: 1002, name: "B")
        let epgA = try makeEPG(title: "Program A")
        let epgB = try makeEPG(title: "Program B")

        vm.epgLoader = { streamId, _ in
            if streamId == 1001 {
                try await Task.sleep(nanoseconds: 250_000_000)
                return epgA
            }
            return epgB
        }

        vm.selectStream(streamA)
        vm.selectStream(streamB)
        try await Task.sleep(nanoseconds: 350_000_000)

        XCTAssertEqual(vm.selectedStream?.streamId, 1002)
        XCTAssertEqual(vm.epg.first?.title, "Program B")
    }

    @MainActor
    func testSelectStreamCachesPlaybackURLsAndClearSelectedStreamResetsThem() throws {
        APIClient.shared.configureSession(
            baseURL: "https://provider.example.com/player_api.php",
            username: "user",
            password: "pass"
        )

        let vm = LiveTVViewModel()
        let stream = try makeLiveStream(id: 4001, name: "Canal Cache", containerExtension: "m3u8")

        vm.selectStream(stream)

        XCTAssertEqual(vm.selectedStream?.streamId, 4001)
        XCTAssertEqual(
            vm.selectedStreamPlaybackURLs.map(\.absoluteString),
            StreamPlayer.livePlaybackURLs(
                streamId: 4001,
                containerExtension: "m3u8",
                directSource: nil
            ).map(\.absoluteString)
        )

        vm.clearSelectedStream()

        XCTAssertNil(vm.selectedStream)
        XCTAssertTrue(vm.selectedStreamPlaybackURLs.isEmpty)
        XCTAssertTrue(vm.epg.isEmpty)
    }

    @MainActor
    func testLoadStreamsDoesNotAutoSelectFirstStream() async throws {
        APIClient.shared.configureSession(
            baseURL: "https://provider.example.com/player_api.php",
            username: "user",
            password: "pass"
        )

        let vm = LiveTVViewModel()
        vm.categories = [
            LiveCategory(categoryId: LiveTVViewModel.allCategoryId, categoryName: "Todos")
        ]
        vm.selectedCategoryId = LiveTVViewModel.allCategoryId

        let prefetchedStreams = [
            try makeLiveStream(id: 2001, name: "Canal 1"),
            try makeLiveStream(id: 2002, name: "Canal 2")
        ]

        await vm.loadStreams(prefetchedAllStreams: prefetchedStreams, updateLoading: false)

        XCTAssertEqual(vm.streams.count, 2)
        XCTAssertNil(vm.selectedStream)
        XCTAssertTrue(vm.epg.isEmpty)
    }

    @MainActor
    func testPrepareForEntryClearsSearchAndTransientErrors() throws {
        let vm = LiveTVViewModel()
        let stream = try makeLiveStream(id: 3001, name: "Canal Inicial")

        vm.categories = [
            LiveCategory(categoryId: LiveTVViewModel.allCategoryId, categoryName: "Todos"),
            LiveCategory(categoryId: "10", categoryName: "Público")
        ]
        vm.streams = [stream]
        vm.searchText = "brasil"
        vm.errorMessage = "Erro antigo"
        vm.streamError = "Falha antiga"

        vm.prepareForEntry(resetSearch: true)

        XCTAssertEqual(vm.searchText, "")
        XCTAssertNil(vm.errorMessage)
        XCTAssertNil(vm.streamError)
        XCTAssertEqual(vm.categories.count, 2)
        XCTAssertEqual(vm.streams.count, 1)
    }

    @MainActor
    func testCurrentAndNextProgrammeReturnsActiveAndUpcomingItems() throws {
        let vm = LiveTVViewModel()
        let now = Date()
        vm.epg = [
            try makeEPGProgramme(
                title: "Programa atual",
                start: now.addingTimeInterval(-600),
                end: now.addingTimeInterval(1200)
            ),
            try makeEPGProgramme(
                title: "Próximo programa",
                start: now.addingTimeInterval(1200),
                end: now.addingTimeInterval(2400)
            )
        ]

        let nowNext = vm.currentAndNextProgramme(referenceDate: now)
        XCTAssertEqual(nowNext.current?.title, "Programa atual")
        XCTAssertEqual(nowNext.next?.title, "Próximo programa")
        XCTAssertNotNil(vm.formattedProgrammeTimeRange(nowNext.current))
    }

    @MainActor
    func testCurrentAndNextProgrammeGracefullyHandlesInvalidAndEmptySchedule() throws {
        let vm = LiveTVViewModel()
        let invalidData = """
        [
          {
            "id": "epg-invalid",
            "title": "Sem horário",
            "start": "",
            "end": ""
          }
        ]
        """.data(using: .utf8) ?? Data()
        vm.epg = try JSONDecoder().decode([EpgProgramme].self, from: invalidData)

        let resultWithInvalid = vm.currentAndNextProgramme(referenceDate: Date())
        XCTAssertNil(resultWithInvalid.current)
        XCTAssertNil(resultWithInvalid.next)

        vm.epg = []
        let emptyResult = vm.currentAndNextProgramme(referenceDate: Date())
        XCTAssertNil(emptyResult.current)
        XCTAssertNil(emptyResult.next)
    }

    @MainActor
    private func makeLiveStream(
        id: Int,
        name: String,
        containerExtension: String? = nil,
        directSource: String? = nil
    ) throws -> LiveStream {
        let containerExtensionField = containerExtension.map { #""container_extension": "\#($0)","# } ?? ""
        let directSourceField = directSource.map { #""direct_source": "\#($0)","# } ?? ""
        let data = """
        {
          "stream_id": \(id),
          \(containerExtensionField)
          \(directSourceField)
          "name": "\(name)"
        }
        """.data(using: .utf8) ?? Data()
        return try JSONDecoder().decode(LiveStream.self, from: data)
    }

    @MainActor
    private func makeEPG(title: String) throws -> [EpgProgramme] {
        let data = """
        [
          {
            "id": "epg-\(title)",
            "title": "\(title)",
            "start": "2026-01-01 10:00:00",
            "end": "2026-01-01 11:00:00"
          }
        ]
        """.data(using: .utf8) ?? Data()
        return try JSONDecoder().decode([EpgProgramme].self, from: data)
    }

    @MainActor
    private func makeEPGProgramme(title: String, start: Date, end: Date) throws -> EpgProgramme {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let data = """
        {
          "id": "epg-\(title)",
          "title": "\(title)",
          "start": "\(formatter.string(from: start))",
          "end": "\(formatter.string(from: end))"
        }
        """.data(using: .utf8) ?? Data()
        return try JSONDecoder().decode(EpgProgramme.self, from: data)
    }
}
