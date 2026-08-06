// AlphaX — Media Server API Models
// Codable models for server API responses

import Foundation

private let nullLikeStringTokens: Set<String> = [
    "null",
    "<null>",
    "(null)",
    "nil",
    "undefined"
]

private func sanitizeLossyString(_ raw: String?) -> String? {
    guard var value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
        return nil
    }
    if nullLikeStringTokens.contains(value.lowercased()) {
        return nil
    }
    value = value.replacingOccurrences(of: "\\/", with: "/")
    return value
}

private func stablePositiveIdentifier(from seed: String) -> Int {
    var hash: UInt64 = 1_469_598_103_934_665_603 // FNV-1a offset basis
    for byte in seed.utf8 {
        hash ^= UInt64(byte)
        hash &*= 1_099_511_628_211 // FNV-1a prime
    }
    return Int(hash % UInt64(Int32.max - 1)) + 1
}

private func decodeBase64String(_ value: String) -> String? {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }

    let normalized = trimmed.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    let padding = normalized.count % 4
    let padded = padding == 0 ? normalized : normalized + String(repeating: "=", count: 4 - padding)

    guard let data = Data(base64Encoded: padded) else {
        return nil
    }
    if let decodedUTF8 = String(data: data, encoding: .utf8) {
        return decodedUTF8.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    if let decodedLatin1 = String(data: data, encoding: .isoLatin1) {
        return decodedLatin1.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    return nil
}

private func decodePossiblyEncodedText(_ raw: String?) -> String? {
    guard let sanitized = sanitizeLossyString(raw) else { return nil }

    if let decodedBase64 = decodeBase64String(sanitized),
       !decodedBase64.isEmpty,
       decodedBase64.count <= max(512, sanitized.count * 2) {
        return decodedBase64
    }

    let plusFixed = sanitized.replacingOccurrences(of: "+", with: " ")
    if let percentDecoded = plusFixed.removingPercentEncoding,
       let sanitizedPercent = sanitizeLossyString(percentDecoded),
       !sanitizedPercent.isEmpty {
        return sanitizedPercent
    }

    return sanitized
}

private extension KeyedDecodingContainer {
    func normalizeCategoryTokens(from value: String) -> [String] {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let withoutBrackets = trimmed
            .replacingOccurrences(of: "[", with: "")
            .replacingOccurrences(of: "]", with: "")
            .replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: "'", with: "")

        if withoutBrackets.contains(",") || withoutBrackets.contains(";") || withoutBrackets.contains("|") {
            return withoutBrackets
                .split(whereSeparator: { $0 == "," || $0 == ";" || $0 == "|" })
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }

        return [withoutBrackets]
    }

    func decodeLossyString(forKey key: Key) -> String? {
        if let value = try? decodeIfPresent(String.self, forKey: key) {
            return sanitizeLossyString(value)
        }
        if let value = try? decodeIfPresent(Int.self, forKey: key) {
            return sanitizeLossyString(String(value))
        }
        if let value = try? decodeIfPresent(Double.self, forKey: key) {
            return sanitizeLossyString(String(value))
        }
        if let value = try? decodeIfPresent(Bool.self, forKey: key) {
            return sanitizeLossyString(String(value))
        }
        return nil
    }
    
    func decodeLossyInt(forKey key: Key) -> Int? {
        if let value = try? decodeIfPresent(Int.self, forKey: key) {
            return value
        }
        if let value = try? decodeIfPresent(Double.self, forKey: key) {
            return Int(value)
        }
        guard let value = decodeLossyString(forKey: key) else { return nil }
        if let parsed = Int(value) {
            return parsed
        }
        let normalized = value.replacingOccurrences(of: ",", with: ".")
        if let parsed = Double(normalized) {
            return Int(parsed)
        }
        if let range = normalized.range(of: "-?\\d+", options: .regularExpression) {
            return Int(String(normalized[range]))
        }
        return nil
    }
    
    func decodeLossyDouble(forKey key: Key) -> Double? {
        if let value = try? decodeIfPresent(Double.self, forKey: key) {
            return value
        }
        if let value = try? decodeIfPresent(Int.self, forKey: key) {
            return Double(value)
        }
        guard let value = decodeLossyString(forKey: key) else { return nil }
        let normalized = value.replacingOccurrences(of: ",", with: ".")
        if let parsed = Double(normalized) {
            return parsed
        }
        if let range = normalized.range(of: "-?\\d+(?:\\.\\d+)?", options: .regularExpression) {
            return Double(String(normalized[range]))
        }
        return nil
    }
    
    func decodeStringArrayOrSingle(forKey key: Key) -> [String]? {
        if let single = decodeLossyString(forKey: key) {
            let values = normalizeCategoryTokens(from: single)
            return values.isEmpty ? nil : values
        }
        if let values = try? decodeIfPresent([String].self, forKey: key) {
            let normalized = values.flatMap { normalizeCategoryTokens(from: $0) }
            return normalized.isEmpty ? nil : normalized
        }
        if let values = try? decodeIfPresent([Int].self, forKey: key) {
            return values.map(String.init)
        }
        return nil
    }
}

private struct AnyCodingKey: CodingKey, Hashable {
    let stringValue: String
    let intValue: Int?

    init?(stringValue: String) {
        self.stringValue = stringValue
        self.intValue = Int(stringValue)
    }

    init?(intValue: Int) {
        self.stringValue = String(intValue)
        self.intValue = intValue
    }
}

// MARK: - Auth
struct ServerAuthResponse: Codable {
    let userInfo: UserInfo?
    let serverInfo: ServerInfo?
    
    enum CodingKeys: String, CodingKey {
        case userInfo = "user_info"
        case serverInfo = "server_info"
    }
}

struct UserInfo: Codable {
    let auth: Int?
    let username: String?
    let password: String?
    let message: String?
    let status: String?
    let expDate: String?
    let isTrial: String?
    let activeCons: String?
    let createdAt: String?
    let maxConnections: String?
    let allowedOutputFormats: [String]?
    
    enum CodingKeys: String, CodingKey {
        case auth, username, password, message, status
        case expDate = "exp_date"
        case isTrial = "is_trial"
        case activeCons = "active_cons"
        case createdAt = "created_at"
        case maxConnections = "max_connections"
        case allowedOutputFormats = "allowed_output_formats"
    }
}

struct ServerInfo: Codable {
    let url: String?
    let port: String?
    let httpsPort: String?
    let serverProtocol: String?
    let rtmpPort: String?
    let timezone: String?
    let timestampNow: Int?
    let timeNow: String?
    
    enum CodingKeys: String, CodingKey {
        case url, port, timezone, timeNow = "time_now"
        case httpsPort = "https_port"
        case serverProtocol = "server_protocol"
        case rtmpPort = "rtmp_port"
        case timestampNow = "timestamp_now"
    }
}

// MARK: - Categories
struct LiveCategory: Decodable, Identifiable {
    let categoryId: String
    let categoryName: String
    
    var id: String { categoryId }
    
    init(categoryId: String, categoryName: String) {
        self.categoryId = categoryId
        self.categoryName = categoryName
    }
    
    enum CodingKeys: String, CodingKey {
        case categoryId = "category_id"
        case categoryName = "category_name"
        case id
        case name
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        categoryId = c.decodeLossyString(forKey: .categoryId)
            ?? c.decodeLossyString(forKey: .id)
            ?? UUID().uuidString
        categoryName = c.decodeLossyString(forKey: .categoryName)
            ?? c.decodeLossyString(forKey: .name)
            ?? "Sem categoria"
    }
}

struct VodCategory: Decodable, Identifiable {
    let categoryId: String
    let categoryName: String
    
    var id: String { categoryId }
    
    init(categoryId: String, categoryName: String) {
        self.categoryId = categoryId
        self.categoryName = categoryName
    }
    
    enum CodingKeys: String, CodingKey {
        case categoryId = "category_id"
        case categoryName = "category_name"
        case id
        case name
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        categoryId = c.decodeLossyString(forKey: .categoryId)
            ?? c.decodeLossyString(forKey: .id)
            ?? UUID().uuidString
        categoryName = c.decodeLossyString(forKey: .categoryName)
            ?? c.decodeLossyString(forKey: .name)
            ?? "Sem categoria"
    }
}

struct SeriesCategory: Decodable, Identifiable {
    let categoryId: String
    let categoryName: String
    
    var id: String { categoryId }
    
    init(categoryId: String, categoryName: String) {
        self.categoryId = categoryId
        self.categoryName = categoryName
    }
    
    enum CodingKeys: String, CodingKey {
        case categoryId = "category_id"
        case categoryName = "category_name"
        case id
        case name
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        categoryId = c.decodeLossyString(forKey: .categoryId)
            ?? c.decodeLossyString(forKey: .id)
            ?? UUID().uuidString
        categoryName = c.decodeLossyString(forKey: .categoryName)
            ?? c.decodeLossyString(forKey: .name)
            ?? "Sem categoria"
    }
}

// MARK: - Streams
struct LiveStream: Decodable, Identifiable {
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
    
    var id: Int { streamId }
    
    enum CodingKeys: String, CodingKey {
        case num, name, added
        case id
        case streamType = "stream_type"
        case streamId = "stream_id"
        case streamIcon = "stream_icon"
        case epgChannelId = "epg_channel_id"
        case categoryIds = "category_id"
        case categoryName = "category_name"
        case legacyCategoryName = "category"
        case containerExtension = "container_extension"
        case directSource = "direct_source"
        case fallbackURL = "url"
    }

    init(
        num: Int?,
        name: String,
        streamType: String?,
        streamId: Int,
        streamIcon: String?,
        epgChannelId: String?,
        added: String?,
        categoryIds: [String]?,
        categoryName: String?,
        containerExtension: String?,
        directSource: String?
    ) {
        self.num = num
        self.name = name
        self.streamType = streamType
        self.streamId = streamId
        self.streamIcon = streamIcon
        self.epgChannelId = epgChannelId
        self.added = added
        self.categoryIds = categoryIds
        self.categoryName = categoryName
        self.containerExtension = containerExtension
        self.directSource = directSource
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        num = c.decodeLossyInt(forKey: .num)
        name = c.decodeLossyString(forKey: .name) ?? "Canal sem nome"
        streamType = c.decodeLossyString(forKey: .streamType)
        let decodedDirectSource = c.decodeLossyString(forKey: .directSource)
            ?? c.decodeLossyString(forKey: .fallbackURL)
        let fallbackSeed = [
            name,
            String(num ?? -1),
            c.decodeLossyString(forKey: .added) ?? "",
            c.decodeLossyString(forKey: .streamIcon) ?? "",
            decodedDirectSource ?? ""
        ].joined(separator: "|")
        streamId = c.decodeLossyInt(forKey: .streamId)
            ?? c.decodeLossyInt(forKey: .id)
            ?? stablePositiveIdentifier(from: fallbackSeed)
        streamIcon = c.decodeLossyString(forKey: .streamIcon)
        epgChannelId = c.decodeLossyString(forKey: .epgChannelId)
        added = c.decodeLossyString(forKey: .added)
        categoryIds = c.decodeStringArrayOrSingle(forKey: .categoryIds)
        categoryName = c.decodeLossyString(forKey: .categoryName) ?? c.decodeLossyString(forKey: .legacyCategoryName)
        containerExtension = c.decodeLossyString(forKey: .containerExtension)
        directSource = decodedDirectSource
    }
}

struct VodStream: Decodable, Identifiable {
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
    
    var id: Int { streamId }
    
    enum CodingKeys: String, CodingKey {
        case num, name, added, rating
        case id
        case streamType = "stream_type"
        case streamId = "stream_id"
        case streamIcon = "stream_icon"
        case rating5based = "rating_5based"
        case categoryIds = "category_id"
        case containerExtension = "container_extension"
        case customSid = "custom_sid"
        case directSource = "direct_source"
        case fallbackURL = "url"
    }

    init(
        num: Int?,
        name: String,
        streamType: String?,
        streamId: Int,
        streamIcon: String?,
        rating: String?,
        rating5based: Double?,
        added: String?,
        categoryIds: [String]?,
        containerExtension: String?,
        customSid: String?,
        directSource: String?
    ) {
        self.num = num
        self.name = name
        self.streamType = streamType
        self.streamId = streamId
        self.streamIcon = streamIcon
        self.rating = rating
        self.rating5based = rating5based
        self.added = added
        self.categoryIds = categoryIds
        self.containerExtension = containerExtension
        self.customSid = customSid
        self.directSource = directSource
    }
    
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        num = c.decodeLossyInt(forKey: .num)
        name = c.decodeLossyString(forKey: .name) ?? "Conteudo sem nome"
        streamType = c.decodeLossyString(forKey: .streamType)
        let decodedDirectSource = c.decodeLossyString(forKey: .directSource)
            ?? c.decodeLossyString(forKey: .fallbackURL)
        let fallbackSeed = [
            name,
            String(num ?? -1),
            c.decodeLossyString(forKey: .added) ?? "",
            c.decodeLossyString(forKey: .streamIcon) ?? "",
            decodedDirectSource ?? ""
        ].joined(separator: "|")
        streamId = c.decodeLossyInt(forKey: .streamId)
            ?? c.decodeLossyInt(forKey: .id)
            ?? stablePositiveIdentifier(from: fallbackSeed)
        streamIcon = c.decodeLossyString(forKey: .streamIcon)
        rating = c.decodeLossyString(forKey: .rating)
        rating5based = c.decodeLossyDouble(forKey: .rating5based)
        added = c.decodeLossyString(forKey: .added)
        categoryIds = c.decodeStringArrayOrSingle(forKey: .categoryIds)
        containerExtension = c.decodeLossyString(forKey: .containerExtension)
        customSid = c.decodeLossyString(forKey: .customSid)
        directSource = decodedDirectSource
    }
}

struct SeriesInfo: Decodable, Identifiable {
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
    
    var id: String { seriesId ?? name }
    
    enum CodingKeys: String, CodingKey {
        case num, name, cover, plot, cast, director, genre, rating
        case seriesId = "series_id"
        case releaseDate = "releaseDate"
        case releaseDateAlt = "release_date"
        case year
        case rating5based = "rating_5based"
        case categoryIds = "category_id"
        case youtubeTrailer = "youtube_trailer"
    }

    init(
        num: Int?,
        name: String,
        seriesId: String?,
        cover: String?,
        plot: String?,
        cast: String?,
        director: String?,
        genre: String?,
        releaseDate: String?,
        rating: String?,
        rating5based: Double?,
        categoryIds: [String]?,
        youtubeTrailer: String?
    ) {
        self.num = num
        self.name = name
        self.seriesId = seriesId
        self.cover = cover
        self.plot = plot
        self.cast = cast
        self.director = director
        self.genre = genre
        self.releaseDate = releaseDate
        self.rating = rating
        self.rating5based = rating5based
        self.categoryIds = categoryIds
        self.youtubeTrailer = youtubeTrailer
    }
    
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        num = c.decodeLossyInt(forKey: .num)
        name = c.decodeLossyString(forKey: .name) ?? "Serie sem nome"
        seriesId = c.decodeLossyString(forKey: .seriesId)
        cover = c.decodeLossyString(forKey: .cover)
        plot = c.decodeLossyString(forKey: .plot)
        cast = c.decodeLossyString(forKey: .cast)
        director = c.decodeLossyString(forKey: .director)
        genre = c.decodeLossyString(forKey: .genre)
        releaseDate = c.decodeLossyString(forKey: .releaseDate) ?? c.decodeLossyString(forKey: .releaseDateAlt) ?? c.decodeLossyString(forKey: .year)
        rating = c.decodeLossyString(forKey: .rating)
        rating5based = c.decodeLossyDouble(forKey: .rating5based)
        categoryIds = c.decodeStringArrayOrSingle(forKey: .categoryIds)
        youtubeTrailer = c.decodeLossyString(forKey: .youtubeTrailer)
    }
}

struct Episode: Decodable, Identifiable {
    let id: String
    let episodeId: String?
    let streamId: String?
    let episodeNum: Int?
    let title: String?
    let directSource: String?
    let containerExtension: String?
    let info: EpisodeInfo?
    let customSid: String?
    let added: String?

    var playbackIdentifiers: [String] {
        var identifiers: [String] = []
        func append(_ raw: String?) {
            guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return }
            if identifiers.contains(value) { return }
            identifiers.append(value)
        }
        // Series playback is usually keyed by episode_id on /series/... URLs.
        // Keep stream_id as fallback because some providers only expose that.
        append(episodeId)
        append(id)       // normalized id chosen during decode
        append(streamId)
        append(customSid)
        return identifiers
    }
    
    enum CodingKeys: String, CodingKey {
        case id, title, added
        case episodeId = "episode_id"
        case streamId = "stream_id"
        case episodeNum = "episode_num"
        case directSource = "direct_source"
        case streamURL = "stream_url"
        case fallbackURL = "url"
        case containerExtension = "container_extension"
        case info
        case customSid = "custom_sid"
    }
    
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedDirectSource = c.decodeLossyString(forKey: .directSource)
            ?? c.decodeLossyString(forKey: .streamURL)
            ?? c.decodeLossyString(forKey: .fallbackURL)
        episodeId = c.decodeLossyString(forKey: .episodeId)
        streamId = c.decodeLossyString(forKey: .streamId)
        let fallbackSeed = [
            c.decodeLossyString(forKey: .title) ?? "",
            c.decodeLossyString(forKey: .episodeNum) ?? "",
            decodedDirectSource ?? ""
        ].joined(separator: "|")
        // Playback endpoints are keyed by episode/stream id on most providers.
        // Prefer those fields over generic "id" to avoid 401/403 on /series/... URLs.
        id =
            episodeId
            ?? streamId
            ?? c.decodeLossyString(forKey: .id)
            ?? "ep-\(stablePositiveIdentifier(from: fallbackSeed))"
        episodeNum = c.decodeLossyInt(forKey: .episodeNum)
        title = c.decodeLossyString(forKey: .title)
        directSource = decodedDirectSource
        containerExtension = c.decodeLossyString(forKey: .containerExtension)
        info = try c.decodeIfPresent(EpisodeInfo.self, forKey: .info)
        customSid = c.decodeLossyString(forKey: .customSid)
        added = c.decodeLossyString(forKey: .added)
    }
}

struct SeriesInfoResponse: Decodable {
    let info: SeriesDetailInfo?
    let seasons: [SeriesSeason]?
    let episodes: [String: [Episode]]?

    enum CodingKeys: String, CodingKey {
        case info, seasons, episodes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        info = try c.decodeIfPresent(SeriesDetailInfo.self, forKey: .info)
        seasons = try? c.decodeIfPresent([SeriesSeason].self, forKey: .seasons)

        if let decodedEpisodes = try? c.decode([String: [Episode]].self, forKey: .episodes) {
            episodes = decodedEpisodes
            return
        }

        if let dictEpisodes = try? c.decode([String: [String: Episode]].self, forKey: .episodes) {
            episodes = dictEpisodes.mapValues { episodesMap in
                episodesMap.values.sorted { ($0.episodeNum ?? 0) < ($1.episodeNum ?? 0) }
            }
            return
        }

        // Some providers return seasons directly at root:
        // {"1": {"1": {...episode...}, "2": {...}}, "2": {...}}
        let raw = try decoder.container(keyedBy: AnyCodingKey.self)
        var rootEpisodes: [String: [Episode]] = [:]
        for key in raw.allKeys {
            let keyName = key.stringValue
            if keyName == "info" || keyName == "seasons" || keyName == "episodes" {
                continue
            }
            if let byIndex = try? raw.decode([String: Episode].self, forKey: key) {
                rootEpisodes[keyName] = byIndex.values.sorted { ($0.episodeNum ?? 0) < ($1.episodeNum ?? 0) }
                continue
            }
            if let list = try? raw.decode([Episode].self, forKey: key) {
                rootEpisodes[keyName] = list.sorted { ($0.episodeNum ?? 0) < ($1.episodeNum ?? 0) }
            }
        }
        episodes = rootEpisodes.isEmpty ? nil : rootEpisodes
    }
}

struct SeriesSeason: Decodable, Identifiable {
    let seasonNumber: String
    let name: String?

    var id: String { seasonNumber }

    enum CodingKeys: String, CodingKey {
        case seasonNumber = "season_number"
        case name
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        seasonNumber = c.decodeLossyString(forKey: .seasonNumber) ?? ""
        name = c.decodeLossyString(forKey: .name)
    }
}

struct SeriesDetailInfo: Decodable {
    let plot: String?
    let cast: String?
    let director: String?
    let genre: String?
    let releaseDate: String?
    let cover: String?
    let backdropPath: [String]?
    let youtubeTrailer: String?

    var primaryBackdrop: String? { backdropPath?.first }

    enum CodingKeys: String, CodingKey {
        case plot, cast, director, genre, cover
        case releaseDate = "releaseDate"
        case releaseDateAlt = "release_date"
        case year
        case backdropPath = "backdrop_path"
        case youtubeTrailer = "youtube_trailer"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        plot = c.decodeLossyString(forKey: .plot)
        cast = c.decodeLossyString(forKey: .cast)
        director = c.decodeLossyString(forKey: .director)
        genre = c.decodeLossyString(forKey: .genre)
        releaseDate = c.decodeLossyString(forKey: .releaseDate)
            ?? c.decodeLossyString(forKey: .releaseDateAlt)
            ?? c.decodeLossyString(forKey: .year)
        cover = c.decodeLossyString(forKey: .cover)
        backdropPath = c.decodeStringArrayOrSingle(forKey: .backdropPath)
        youtubeTrailer = c.decodeLossyString(forKey: .youtubeTrailer)
    }
}

struct EpisodeInfo: Codable {
    let movieImage: String?
    let plot: String?
    let duration: String?
    let durationSecs: Int?
    
    enum CodingKeys: String, CodingKey {
        case plot, duration
        case movieImage = "movie_image"
        case durationSecs = "duration_secs"
    }
}

// MARK: - EPG
struct EpgProgramme: Decodable, Identifiable {
    let epgId: String?
    let title: String?
    let lang: String?
    let start: String?
    let end: String?
    let description: String?
    let channelId: String?
    let startTimestamp: String?
    let endTimestamp: String?
    
    var id: String { epgId ?? "\(channelId ?? "")-\(start ?? "")" }
    
    enum CodingKeys: String, CodingKey {
        case title, lang, start, end, description
        case epgId = "id"
        case channelId = "channel_id"
        case startTimestamp = "start_timestamp"
        case endTimestamp = "end_timestamp"
    }

    init(
        epgId: String?,
        title: String?,
        lang: String?,
        start: String?,
        end: String?,
        description: String?,
        channelId: String?,
        startTimestamp: String?,
        endTimestamp: String?
    ) {
        self.epgId = epgId
        self.title = title
        self.lang = lang
        self.start = start
        self.end = end
        self.description = description
        self.channelId = channelId
        self.startTimestamp = startTimestamp
        self.endTimestamp = endTimestamp
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        epgId = c.decodeLossyString(forKey: .epgId)
        title = decodePossiblyEncodedText(c.decodeLossyString(forKey: .title))
        lang = c.decodeLossyString(forKey: .lang)
        start = decodePossiblyEncodedText(c.decodeLossyString(forKey: .start))
        end = decodePossiblyEncodedText(c.decodeLossyString(forKey: .end))
        description = decodePossiblyEncodedText(c.decodeLossyString(forKey: .description))
        channelId = c.decodeLossyString(forKey: .channelId)
        startTimestamp = c.decodeLossyString(forKey: .startTimestamp)
        endTimestamp = c.decodeLossyString(forKey: .endTimestamp)
    }
}

// MARK: - VOD Info (from get_vod_info)
struct VodInfoResponse: Decodable {
    let info: VodMovieInfo?
    let movieData: VodMovieData?
    
    enum CodingKeys: String, CodingKey {
        case info
        case movieData = "movie_data"
    }
}

struct VodMovieInfo: Decodable {
    let name: String?
    let title: String?
    let oName: String?
    let cover: String?
    let coverBig: String?
    let movieImage: String?
    let plot: String?
    let cast: String?
    let director: String?
    let genre: String?
    let releaseDate: String?
    let rating: String?
    let rating5based: Double?
    let duration: String?
    let durationSecs: Int?
    let youtubeTrailer: String?
    let tmdbId: String?
    let backdropPath: [String]?
    let country: String?
    
    enum CodingKeys: String, CodingKey {
        case name, title, cover, plot, cast, director, genre, rating, duration, country
        case oName = "o_name"
        case coverBig = "cover_big"
        case movieImage = "movie_image"
        case releaseDate = "releasedate"
        case releaseDateAlt = "release_date"
        case year
        case rating5based = "rating_5based"
        case durationSecs = "duration_secs"
        case youtubeTrailer = "youtube_trailer"
        case tmdbId = "tmdb_id"
        case backdropPath = "backdrop_path"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.decodeLossyString(forKey: .name)
        title = c.decodeLossyString(forKey: .title)
        oName = c.decodeLossyString(forKey: .oName)
        cover = c.decodeLossyString(forKey: .cover)
        coverBig = c.decodeLossyString(forKey: .coverBig)
        movieImage = c.decodeLossyString(forKey: .movieImage)
        plot = c.decodeLossyString(forKey: .plot)
        cast = c.decodeLossyString(forKey: .cast)
        director = c.decodeLossyString(forKey: .director)
        genre = c.decodeLossyString(forKey: .genre)
        releaseDate = c.decodeLossyString(forKey: .releaseDate)
            ?? c.decodeLossyString(forKey: .releaseDateAlt)
            ?? c.decodeLossyString(forKey: .year)
        rating = c.decodeLossyString(forKey: .rating)
        rating5based = c.decodeLossyDouble(forKey: .rating5based)
        duration = c.decodeLossyString(forKey: .duration)
        durationSecs = c.decodeLossyInt(forKey: .durationSecs)
        youtubeTrailer = c.decodeLossyString(forKey: .youtubeTrailer)
        tmdbId = c.decodeLossyString(forKey: .tmdbId)
        backdropPath = c.decodeStringArrayOrSingle(forKey: .backdropPath)
        country = c.decodeLossyString(forKey: .country)
    }
}

struct VodMovieData: Decodable {
    let streamId: Int?
    let name: String?
    let added: String?
    let containerExtension: String?
    let directSource: String?
    
    enum CodingKeys: String, CodingKey {
        case name, added
        case streamId = "stream_id"
        case containerExtension = "container_extension"
        case directSource = "direct_source"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        streamId = c.decodeLossyInt(forKey: .streamId)
        name = c.decodeLossyString(forKey: .name)
        added = c.decodeLossyString(forKey: .added)
        containerExtension = c.decodeLossyString(forKey: .containerExtension)
        directSource = c.decodeLossyString(forKey: .directSource)
    }
}
