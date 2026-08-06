import XCTest
@testable import AlphaXPlayer

final class ParentalControlTests: XCTestCase {
    override func setUp() {
        super.setUp()
        ParentalControl.shared.reset()
    }

    override func tearDown() {
        ParentalControl.shared.reset()
        UserDefaults.standard.removeObject(forKey: AppSettingsStore.Keys.streamFormat)
        super.tearDown()
    }

    func testEnableRejectsInvalidPin() {
        let result = ParentalControl.shared.enable(pin: "12")
        XCTAssertFalse(result.success)
    }

    func testDetectsAdultContentKeywords() {
        XCTAssertTrue(ParentalControl.shared.isAdultContent(name: "Canal XXX HD"))
        XCTAssertTrue(ParentalControl.shared.isAdultContent(name: "Cinema", genre: "Erotic"))
        XCTAssertFalse(ParentalControl.shared.isAdultContent(name: "Discovery Kids"))
    }

    func testDetectsAdultCategoryKeywords() {
        XCTAssertTrue(ParentalControl.shared.isAdultCategory(name: "Adult 18+"))
        XCTAssertFalse(ParentalControl.shared.isAdultCategory(name: "Documentários"))
    }

    func testFilterLiveStreamsHidesAdultWhenEnabled() {
        _ = ParentalControl.shared.enable(pin: "1234")

        let safe = makeLiveStream(id: 10, name: "Discovery Channel", categoryName: "Documentarios")
        let adult = makeLiveStream(id: 11, name: "Canal Play", categoryName: "Adulto")

        let filtered = ParentalControl.shared.filterLiveStreams([safe, adult])
        XCTAssertEqual(filtered.map(\.streamId), [10])
    }

    func testFilterLiveCategoriesHidesAdultWhenEnabled() {
        _ = ParentalControl.shared.enable(pin: "1234")

        let categories = [
            LiveCategory(categoryId: "1", categoryName: "Esportes"),
            LiveCategory(categoryId: "99", categoryName: "Adult 18+")
        ]
        let filtered = ParentalControl.shared.filterLiveCategories(categories)
        XCTAssertEqual(filtered.map(\.categoryId), ["1"])
    }

    func testResetStreamFormatIfServerDefinedMigratesLegacyValues() {
        UserDefaults.standard.set(StreamFormatPreference.m3u8.rawValue, forKey: AppSettingsStore.Keys.streamFormat)
        AppSettingsStore.resetStreamFormatIfServerDefined()
        XCTAssertEqual(AppSettingsStore.streamFormat, .automatic)

        UserDefaults.standard.set(StreamFormatPreference.ts.rawValue, forKey: AppSettingsStore.Keys.streamFormat)
        AppSettingsStore.resetStreamFormatIfServerDefined()
        XCTAssertEqual(AppSettingsStore.streamFormat, .automatic)

        UserDefaults.standard.set(StreamFormatPreference.mp4.rawValue, forKey: AppSettingsStore.Keys.streamFormat)
        AppSettingsStore.resetStreamFormatIfServerDefined()
        XCTAssertEqual(AppSettingsStore.streamFormat, .mp4)
    }

    private func makeLiveStream(id: Int, name: String, categoryName: String) -> LiveStream {
        let payload = """
        {
          "stream_id": \(id),
          "name": "\(name)",
          "category_name": "\(categoryName)"
        }
        """
        return try! JSONDecoder().decode(LiveStream.self, from: Data(payload.utf8))
    }
}
