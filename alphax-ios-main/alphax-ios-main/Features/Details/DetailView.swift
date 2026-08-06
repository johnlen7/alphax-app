import SwiftUI
#if os(iOS)
import UIKit
#endif

struct DetailView: View {
    @Environment(\.layoutMetrics) private var layout
    @Environment(\.openURL) private var openURL

    enum Content {
        case vod(VodStream)
        case series(SeriesInfo)
    }

    let content: Content
    let onBack: () -> Void
    let onWatch: (URL, [URL], Double?, Double?, PlaybackProgressContext?, (() -> Void)?) -> Void

    @StateObject private var seriesVM = DetailViewModel()
    @State private var isResolvingPlayback = false

    var body: some View {
        GeometryReader { geo in
            #if os(iOS)
            let screenBounds = UIScreen.main.bounds
            let backdropSize = CGSize(width: screenBounds.width, height: screenBounds.height)
            #else
            let backdropSize = geo.size
            #endif

            ZStack {
                backdropBackground(in: backdropSize)

                ScrollView(showsIndicators: false) {
                    contentLayout(in: geo)
                        .padding(.top, topContentPadding(for: geo.size, safeTop: geo.safeAreaInsets.top))
                        .padding(.bottom, bottomContentPadding(for: geo.size, safeBottom: geo.safeAreaInsets.bottom))
                        .padding(.leading, horizontalContentPadding(for: geo.size, safeInset: geo.safeAreaInsets.leading))
                        .padding(.trailing, horizontalContentPadding(for: geo.size, safeInset: geo.safeAreaInsets.trailing))
                        .frame(maxWidth: layout.maxContentWidth)
                        .frame(maxWidth: .infinity, alignment: .top)
                }
                .overlay(alignment: .topLeading) {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: layout.iconSize(.medium), weight: .semibold))
                            .foregroundColor(.white)
                            .padding(AlphaXSpacing.sm)
                            .background(Color.black.opacity(0.42))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(String(localized: "accessibility.back"))
                    .padding(.top, max(AlphaXSpacing.sm, geo.safeAreaInsets.top + 4))
                    .padding(.leading, AlphaXSpacing.sm)
                }
                
                if isResolvingPlayback {
                    Color.black.opacity(0.6).ignoresSafeArea()
                    VStack(spacing: AlphaXSpacing.md) {
                        ProgressView()
                            .controlSize(.large)
                            .tint(.white)
                        Text(String(localized: "detail.preparing_video"))
                            .font(.headline)
                            .foregroundColor(.white)
                    }
                }
            }
        }
        .task(id: contentTaskID) {
            seriesVM.reset()
            if isDemoContent { return }
            switch content {
            case .series(let s):
                if let id = s.seriesId {
                    await seriesVM.loadSeriesInfo(seriesId: id, seriesName: s.name)
                }
            case .vod(let v):
                await seriesVM.loadVodInfo(streamId: v.streamId)
            }
        }
        .preferredColorScheme(.dark)
    }

    private var contentTaskID: String {
        switch content {
        case .vod(let v):
            return "vod-\(v.streamId)"
        case .series(let s):
            return "series-\(s.seriesId ?? s.name)"
        }
    }

    private func contentLayout(in geo: GeometryProxy) -> some View {
        let iPhoneLandscape = isIPhoneLandscape(for: geo.size)
        let compactLandscapePhone = isCompactLandscapePhone(for: geo.size)
        let isHorizontalLayout = geo.size.width >= 700 || iPhoneLandscape
        let columnSpacing = compactLandscapePhone
            ? AlphaXSpacing.md
            : max(AlphaXSpacing.lg, min(AlphaXSpacing.xl, geo.size.width * 0.03))

        return VStack(alignment: .leading, spacing: AlphaXSpacing.xl) {
            if isHorizontalLayout {
                HStack(alignment: .top, spacing: columnSpacing) {
                    mainInfoColumn(compactLandscapePhone: compactLandscapePhone)
                        .frame(maxWidth: geo.size.width * (compactLandscapePhone ? 0.68 : 0.64), alignment: .leading)

                    Spacer(minLength: 0)

                    posterPanel(compactLandscapePhone: compactLandscapePhone)
                        .frame(maxWidth: geo.size.width * (compactLandscapePhone ? 0.32 : 0.36), alignment: .trailing)
                }
            } else {
                VStack(alignment: .leading, spacing: AlphaXSpacing.lg) {
                    posterPanel(compactLandscapePhone: compactLandscapePhone)
                        .frame(maxWidth: .infinity, alignment: .center)

                    mainInfoColumn(compactLandscapePhone: compactLandscapePhone)
                }
            }

            if case .series(let s) = content {
                seriesSection(series: s)
            }
        }
    }

    private func mainInfoColumn(compactLandscapePhone: Bool) -> some View {
        VStack(alignment: .leading, spacing: AlphaXSpacing.md) {
            Text(titleText)
                .font(compactLandscapePhone ? .system(size: 30, weight: .bold) : .alphaXH1)
                .foregroundColor(.white)
                .lineLimit(3)
                .multilineTextAlignment(.leading)

            metadataRow

            actionButtonsRow(compactLandscapePhone: compactLandscapePhone)

            if seriesVM.isLoading {
                ProgressView()
                    .tint(.white)
                    .scaleEffect(0.95)
            }

            if let errorMsg = seriesVM.errorMessage {
                VStack(spacing: AlphaXSpacing.md) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: layout.iconSize(.large)))
                        .foregroundColor(.yellow)
                    Text(errorMsg)
                        .font(.alphaXBody)
                        .foregroundColor(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                    Button(String(localized: "action.retry")) {
                        Task { await retryContentLoad() }
                    }
                    .font(.alphaXBodyBold)
                    .foregroundColor(.white)
                    .padding(.horizontal, AlphaXSpacing.lg)
                    .padding(.vertical, AlphaXSpacing.sm)
                    .background(Color.alphaXAccent)
                    .clipShape(Capsule())
                }
            }

            if let synopsisText {
                Text(synopsisText)
                    .font(.alphaXBody)
                    .foregroundColor(.white.opacity(0.92))
                    .lineLimit(compactLandscapePhone ? 3 : (layout.deviceClass == .tv ? 5 : 4))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let castText {
                labeledDetailRow(title: String(localized: "detail.cast"), value: castText)
            }

            if let directorText {
                labeledDetailRow(title: String(localized: "detail.director"), value: directorText)
            }
        }
    }

    private var metadataRow: some View {
        HStack(spacing: AlphaXSpacing.sm) {
            if let rating = ratingText {
                HStack(spacing: AlphaXSpacing.xs) {
                    Image(systemName: "star.fill")
                    Text(rating)
                }
                .font(.alphaXCaption)
                .foregroundColor(.black)
                .padding(.horizontal, AlphaXSpacing.sm)
                .padding(.vertical, AlphaXSpacing.xs)
                .background(Color.alphaXRatingBadge)
                .clipShape(Capsule())
            }

            if let year = yearText {
                metadataPill(year)
            }

            if let genre = genreText {
                metadataPill(genre)
                    .lineLimit(1)
            }
        }
    }

    private func metadataPill(_ text: String) -> some View {
        Text(text)
            .font(.alphaXCaption)
            .foregroundColor(.white.opacity(0.9))
            .padding(.horizontal, AlphaXSpacing.sm)
            .padding(.vertical, AlphaXSpacing.xs)
            .background(Color.white.opacity(0.14))
            .clipShape(Capsule())
    }

    private func actionButtonsRow(compactLandscapePhone: Bool) -> some View {
        HStack(spacing: AlphaXSpacing.md) {
            Button(action: watchAction) {
                HStack(spacing: AlphaXSpacing.sm) {
                    Image(systemName: "play.fill")
                        .font(.system(size: layout.iconSize(.small), weight: .bold))
                    Text(watchButtonTitle)
                        .font(.alphaXBodyBold)
                }
                .foregroundColor(.black)
                .padding(.horizontal, compactLandscapePhone ? AlphaXSpacing.md + AlphaXSpacing.xs : AlphaXSpacing.lg)
                .padding(.vertical, compactLandscapePhone ? AlphaXSpacing.xs + 1 : AlphaXSpacing.sm)
                .background(Color.white)
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "accessibility.play"))

            if let trailerURL {
                trailerButton(url: trailerURL)
            }
        }
    }

    private func posterPanel(compactLandscapePhone: Bool) -> some View {
        AlphaXAsyncImage(url: posterURL, imageType: .poster)
            .frame(
                width: posterSize(compactLandscapePhone: compactLandscapePhone).width,
                height: posterSize(compactLandscapePhone: compactLandscapePhone).height
            )
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.white.opacity(0.2), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.55), radius: 24, x: 0, y: 14)
    }

    private var backdropURL: URL? {
        switch content {
        case .vod(let vod):
            return normalizedImageURL(
                seriesVM.vodInfo?.backdropPath?.first
                    ?? seriesVM.vodInfo?.coverBig
                    ?? seriesVM.vodInfo?.movieImage
                    ?? seriesVM.vodInfo?.cover
                    ?? vod.streamIcon
            )
        case .series(let series):
            return normalizedImageURL(
                seriesVM.seriesDetails?.primaryBackdrop
                    ?? seriesVM.seriesDetails?.cover
                    ?? series.cover
            )
        }
    }

    private var posterURL: URL? {
        switch content {
        case .vod(let vod):
            return normalizedImageURL(
                seriesVM.vodInfo?.coverBig
                    ?? seriesVM.vodInfo?.movieImage
                    ?? seriesVM.vodInfo?.cover
                    ?? vod.streamIcon
            )
        case .series(let series):
            return normalizedImageURL(seriesVM.seriesDetails?.cover ?? series.cover)
        }
    }

    private func backdropBackground(in size: CGSize) -> some View {
        ZStack {
            LinearGradient(
                colors: [Color.alphaXBgMid, Color.alphaXBgDark],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            if let backdropURL {
                AlphaXAsyncImage(
                    url: backdropURL,
                    imageType: .backdrop,
                    contentMode: .fill,
                    keepsFixedAspectRatio: false,
                    appliesCornerMask: false
                )
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .ignoresSafeArea()
            }

            Color.black.opacity(0.55)
                .ignoresSafeArea()

            LinearGradient(
                colors: [Color.black.opacity(0.72), Color.black.opacity(0.35), Color.clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .ignoresSafeArea()

            LinearGradient(
                colors: [Color.black.opacity(0.82), Color.black.opacity(0.3), Color.clear],
                startPoint: .bottom,
                endPoint: .top
            )
            .ignoresSafeArea()
        }
        .frame(width: size.width, height: size.height)
        .ignoresSafeArea()
    }

    private func posterSize(compactLandscapePhone: Bool) -> CGSize {
        if compactLandscapePhone {
            return CGSize(width: 112, height: 168)
        }

        switch layout.deviceClass {
        case .iPhone:
            return CGSize(width: 130, height: 195)
        case .iPad:
            return CGSize(width: 200, height: 300)
        case .tv:
            return CGSize(width: 280, height: 420)
        }
    }

    private func isIPhoneLandscape(for size: CGSize) -> Bool {
        layout.deviceClass == .iPhone && size.width > size.height
    }

    private func isCompactLandscapePhone(for size: CGSize) -> Bool {
        isIPhoneLandscape(for: size) && size.height <= 430
    }

    private func topContentPadding(for size: CGSize, safeTop: CGFloat) -> CGFloat {
        if isCompactLandscapePhone(for: size) {
            return max(AlphaXSpacing.md, safeTop + 22)
        }
        return max(AlphaXSpacing.xl, safeTop + 46)
    }

    private func bottomContentPadding(for size: CGSize, safeBottom: CGFloat) -> CGFloat {
        if isCompactLandscapePhone(for: size) {
            return max(AlphaXSpacing.lg, safeBottom + AlphaXSpacing.md)
        }
        return max(AlphaXSpacing.xl, safeBottom + AlphaXSpacing.lg)
    }

    private func horizontalContentPadding(for size: CGSize, safeInset: CGFloat) -> CGFloat {
        let basePadding: CGFloat
        if isCompactLandscapePhone(for: size) {
            basePadding = max(AlphaXSpacing.md, size.width * 0.03)
        } else {
            basePadding = max(AlphaXSpacing.lg, size.width * 0.045)
        }
        return max(basePadding, safeInset + AlphaXSpacing.sm)
    }

    private var episodeThumbnailSize: CGSize {
        switch layout.deviceClass {
        case .iPhone:
            return CGSize(width: 160, height: 90)
        case .iPad:
            return CGSize(width: 220, height: 124)
        case .tv:
            return CGSize(width: 300, height: 169)
        }
    }

    private var titleText: String {
        switch content {
        case .vod(let v): return v.name
        case .series(let s): return s.name
        }
    }

    private var ratingText: String? {
        switch content {
        case .vod(let v): return v.rating ?? seriesVM.vodInfo?.rating
        case .series(let s): return s.rating
        }
    }

    private var genreText: String? {
        switch content {
        case .vod: return seriesVM.vodInfo?.genre
        case .series(let s): return seriesVM.seriesDetails?.genre ?? s.genre
        }
    }

    private var yearText: String? {
        switch content {
        case .vod: return extractYear(from: seriesVM.vodInfo?.releaseDate)
        case .series(let s): return extractYear(from: seriesVM.seriesDetails?.releaseDate ?? s.releaseDate)
        }
    }

    private var isDemoContent: Bool {
        switch content {
        case .vod(let v): return DemoCatalog.isDemoStreamId(v.streamId)
        case .series(let s): return DemoCatalog.isDemoSeriesId(s.seriesId)
        }
    }

    private var synopsisText: String? {
        if isDemoContent { return DemoCatalog.demoPlot }
        switch content {
        case .vod: return seriesVM.vodInfo?.plot
        case .series(let s): return seriesVM.seriesDetails?.plot ?? s.plot
        }
    }

    private var castText: String? {
        if isDemoContent { return DemoCatalog.demoCast }
        switch content {
        case .vod: return seriesVM.vodInfo?.cast
        case .series(let s): return seriesVM.seriesDetails?.cast ?? s.cast
        }
    }

    private var directorText: String? {
        if isDemoContent { return DemoCatalog.demoDirector }
        switch content {
        case .vod: return seriesVM.vodInfo?.director
        case .series(let s): return seriesVM.seriesDetails?.director ?? s.director
        }
    }

    private var trailerURL: URL? {
        switch content {
        case .vod:
            return normalizedTrailerURL(seriesVM.vodInfo?.youtubeTrailer)
        case .series(let s):
            return normalizedTrailerURL(seriesVM.seriesDetails?.youtubeTrailer ?? s.youtubeTrailer)
        }
    }

    private var watchButtonTitle: String {
        let watchLabel = String(localized: "detail.watch")
        let continueLabel = String(localized: "detail.continue")
        let liveLabel = String(localized: "home.live")
        let liveBadge = String(localized: "player.live_badge")
        let resolvedTitle: String

        switch content {
        case .vod(let movie):
            if PlaybackProgressStore.shared.resumeSecondsForMovie(streamId: movie.streamId) != nil {
                resolvedTitle = continueLabel
            } else {
                resolvedTitle = watchLabel
            }
        case .series(let series):
            if PlaybackProgressStore.shared.preferredSeriesStart(seriesId: series.seriesId, seriesName: series.name) != nil {
                resolvedTitle = continueLabel
            } else {
                resolvedTitle = watchLabel
            }
        }

        let normalized = resolvedTitle.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let liveNormalized = liveLabel.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let badgeNormalized = liveBadge.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        if normalized == liveNormalized || normalized == badgeNormalized {
            return watchLabel
        }

        return resolvedTitle
    }

    private func trailerButton(url: URL) -> some View {
        Button(action: { openURL(url) }) {
            HStack(spacing: AlphaXSpacing.sm) {
                Image(systemName: "play.rectangle.fill")
                Text(String(localized: "detail.trailer"))
                    .font(.alphaXBodyBold)
            }
            .foregroundColor(.white)
            .padding(.horizontal, AlphaXSpacing.lg)
            .padding(.vertical, AlphaXSpacing.sm)
            .background(Color.white.opacity(0.08))
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(Color.white.opacity(0.32), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func labeledDetailRow(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: AlphaXSpacing.xs) {
            Text(title)
                .font(.alphaXCaption)
                .foregroundColor(.white.opacity(0.8))
            Text(value)
                .font(.alphaXBody)
                .foregroundColor(.white.opacity(0.92))
                .lineLimit(layout.deviceClass == .tv ? 2 : 1)
        }
    }

    private func seriesSection(series: SeriesInfo) -> some View {
        VStack(alignment: .leading, spacing: AlphaXSpacing.md) {
            if series.seriesId != nil {
                Picker(String(localized: "detail.season"), selection: $seriesVM.selectedSeason) {
                    ForEach(seriesVM.seasons, id: \.self) { season in
                        Text(formattedSeasonLabel(for: season)).tag(season as String?)
                    }
                }
                #if os(tvOS)
                .pickerStyle(.automatic)
                #else
                .pickerStyle(.menu)
                #endif
                .tint(.white)
            }

            Text(String(localized: "detail.episodes"))
                .font(.alphaXH3)
                .foregroundColor(.white)

            if seriesVM.currentEpisodes.isEmpty {
                Text(String(localized: "series.empty"))
                    .font(.alphaXBody)
                    .foregroundColor(.white.opacity(0.7))
                    .padding(.vertical, AlphaXSpacing.sm)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: AlphaXSpacing.md) {
                        ForEach(Array(seriesVM.currentEpisodes.enumerated()), id: \.element.id) { index, episode in
                            Button {
                                playSeriesEpisode(
                                    series: series,
                                    episode: episode,
                                    season: seriesVM.selectedSeason,
                                    index: index,
                                    initialStart: PlaybackProgressStore.shared.resumeSecondsForSeriesEpisode(
                                        seriesId: series.seriesId,
                                        seriesName: series.name,
                                        episodeId: episode.id
                                    )
                                )
                            } label: {
                                episodeCard(series: series, episode: episode, index: index)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(String(localized: "accessibility.play")) \(episode.title ?? "episodio")")
                            #if os(iOS)
                            .contextMenu {
                                let isEpisodeWatched = (PlaybackProgressStore.shared.progressPercentForEpisode(
                                    seriesId: series.seriesId, seriesName: series.name, episodeId: episode.id
                                ) ?? 0) >= 90

                                if isEpisodeWatched {
                                    Button(role: .destructive) {
                                        PlaybackProgressStore.shared.markEpisodeAsUnwatched(
                                            seriesId: series.seriesId, seriesName: series.name
                                        )
                                    } label: {
                                        Label(String(localized: "detail.mark_unwatched"), systemImage: "eye.slash")
                                    }
                                } else {
                                    Button {
                                        let nextEp = findNextEpisode(after: index, in: seriesVM.currentEpisodes)
                                        PlaybackProgressStore.shared.markEpisodeAsWatched(
                                            seriesId: series.seriesId,
                                            seriesName: series.name,
                                            episodeId: episode.id,
                                            contentPoster: series.cover,
                                            seasonNumber: seriesVM.selectedSeason,
                                            episodeNumber: episode.episodeNum,
                                            nextEpisode: nextEp
                                        )
                                    } label: {
                                        Label(String(localized: "detail.mark_watched"), systemImage: "eye.fill")
                                    }
                                }

                                Button {
                                    markAllUpToAsWatched(series: series, upToIndex: index)
                                } label: {
                                    Label(String(localized: "detail.mark_all_up_to"), systemImage: "checkmark.circle")
                                }
                            }
                            #endif
                        }
                    }
                    .padding(.vertical, AlphaXSpacing.xs)
                }
            }
        }
    }

    private func findNextEpisode(after index: Int, in episodes: [Episode]) -> PlaybackNextEpisode? {
        let nextIndex = index + 1
        guard nextIndex < episodes.count else { return nil }
        let next = episodes[nextIndex]
        return PlaybackNextEpisode(episodeId: next.id, title: next.title, seasonNumber: seriesVM.selectedSeason, episodeNumber: next.episodeNum)
    }

    private func markAllUpToAsWatched(series: SeriesInfo, upToIndex: Int) {
        let episodes = seriesVM.currentEpisodes
        for i in 0...min(upToIndex, episodes.count - 1) {
            let ep = episodes[i]
            let nextEp = findNextEpisode(after: i, in: episodes)
            PlaybackProgressStore.shared.markEpisodeAsWatched(
                seriesId: series.seriesId,
                seriesName: series.name,
                episodeId: ep.id,
                contentPoster: series.cover,
                seasonNumber: seriesVM.selectedSeason,
                episodeNumber: ep.episodeNum,
                nextEpisode: nextEp
            )
        }
    }

    private func episodeCard(series: SeriesInfo, episode: Episode, index: Int) -> some View {
        let episodePrefix = String(localized: "detail.episode_prefix")
        let thumbnailURL = normalizedImageURL(episode.info?.movieImage) ?? normalizedImageURL(series.cover)
        let pct = PlaybackProgressStore.shared.progressPercentForEpisode(
            seriesId: series.seriesId,
            seriesName: series.name,
            episodeId: episode.id
        )
        let isWatched = (pct ?? 0) >= 90
        let isNextEpisode: Bool = {
            guard let preferred = PlaybackProgressStore.shared.preferredSeriesStart(seriesId: series.seriesId, seriesName: series.name) else {
                return false
            }
            return preferred.episodeId == episode.id
        }()

        return VStack(alignment: .leading, spacing: AlphaXSpacing.xs) {
            ZStack {
                AlphaXAsyncImage(url: thumbnailURL, imageType: .thumbnail)
                    .frame(width: episodeThumbnailSize.width, height: episodeThumbnailSize.height)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .opacity(isWatched ? 0.5 : 1.0)

                // Progress bar at bottom
                if let pct, pct > 2 {
                    VStack {
                        Spacer()
                        GeometryReader { geo in
                            VStack {
                                Spacer()
                                ZStack(alignment: .leading) {
                                    Rectangle()
                                        .fill(Color.white.opacity(0.25))
                                        .frame(height: 3)
                                    Rectangle()
                                        .fill(isWatched ? Color.green : Color.alphaXAccent)
                                        .frame(width: geo.size.width * min(pct / 100.0, 1.0), height: 3)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 1.5))
                            }
                        }
                        .frame(width: episodeThumbnailSize.width, height: episodeThumbnailSize.height)
                    }
                }

                // Watched badge (top-left)
                if isWatched {
                    VStack {
                        HStack {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(.green)
                                .shadow(color: .black.opacity(0.7), radius: 3)
                                .padding(6)
                            Spacer()
                        }
                        Spacer()
                    }
                    .frame(width: episodeThumbnailSize.width, height: episodeThumbnailSize.height)
                }

                // Play icon (bottom-right)
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Image(systemName: isNextEpisode ? "play.circle.fill" : "play.circle.fill")
                            .font(.system(size: layout.iconSize(.medium), weight: .semibold))
                            .foregroundColor(.white)
                            .padding(AlphaXSpacing.xs)
                    }
                }
                .frame(width: episodeThumbnailSize.width, height: episodeThumbnailSize.height)
            }

            HStack(spacing: AlphaXSpacing.xs) {
                if isNextEpisode {
                    Text(String(localized: "detail.next_episode"))
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.alphaXAccent)
                        .clipShape(Capsule())
                }

                Text(episode.title ?? "Ep \(episode.episodeNum ?? index + 1)")
                    .font(.alphaXBody)
                    .foregroundColor(.white)
                    .lineLimit(1)
            }

            Text("\(episodePrefix) \(episode.episodeNum ?? index + 1)")
                .font(.alphaXCaption)
                .foregroundColor(.white.opacity(0.78))
                .lineLimit(1)
        }
        .padding(AlphaXSpacing.sm)
        .background(Color.black.opacity(0.34))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isNextEpisode ? Color.alphaXAccent.opacity(0.6) : Color.white.opacity(0.12), lineWidth: isNextEpisode ? 2 : 1)
        )
        .frame(width: episodeThumbnailSize.width + AlphaXSpacing.md, alignment: .leading)
        .alphaXFocusableCard()
    }

    private func formattedSeasonLabel(for rawSeason: String) -> String {
        let trimmed = rawSeason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return String(localized: "detail.season") }

        let prefix = String(localized: "detail.season")
        if trimmed.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .contains(prefix.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)) {
            return trimmed
        }
        return "\(prefix) \(trimmed)"
    }

    private func retryContentLoad() async {
        seriesVM.errorMessage = nil
        switch content {
        case .series(let series):
            guard let id = series.seriesId else { return }
            await seriesVM.loadSeriesInfo(seriesId: id)
        case .vod(let vod):
            await seriesVM.loadVodInfo(streamId: vod.streamId)
        }
    }

    private func watchAction() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif

        switch content {
        case .vod(let v):
            if DemoCatalog.isDemoStreamId(v.streamId),
               let sentinel = URL(string: "demo://vod/\(v.streamId)") {
                onWatch(sentinel, [sentinel], nil, nil, .movie(streamId: v.streamId, name: v.name, poster: nil), nil)
                return
            }
            let containerExtension = v.containerExtension ?? seriesVM.vodMovieData?.containerExtension
            let directSource = v.directSource ?? seriesVM.vodMovieData?.directSource
            let resumeSeconds = PlaybackProgressStore.shared.resumeSecondsForMovie(streamId: v.streamId)
            let allURLs = StreamPlayer.vodPlaybackURLs(
                streamId: v.streamId,
                containerExtension: containerExtension,
                directSource: directSource
            )

            isResolvingPlayback = true
            Task {
                let resolvedURLs = await PlaybackResolver.shared.resolve(candidates: allURLs)
                isResolvingPlayback = false
                if let finalURL = resolvedURLs.first {
                    let apiDuration = seriesVM.vodInfo?.durationSecs.map(Double.init)
                    onWatch(finalURL, resolvedURLs, resumeSeconds, apiDuration, .movie(streamId: v.streamId, name: v.name, poster: v.streamIcon), nil)
                }
            }
        case .series(let series):
            if DemoCatalog.isDemoSeriesId(series.seriesId),
               let sentinel = URL(string: "demo://series/\(series.seriesId ?? "demo")") {
                onWatch(sentinel, [sentinel], nil, nil, nil, nil)
                return
            }
            let preferred = PlaybackProgressStore.shared.preferredSeriesStart(
                seriesId: series.seriesId,
                seriesName: series.name
            )

            if let preferred,
               let location = findEpisodeLocation(episodeId: preferred.episodeId) {
                playSeriesEpisode(
                    series: series,
                    episode: location.episode,
                    season: location.season,
                    index: location.index,
                    initialStart: preferred.resumeSeconds
                )
                return
            }

            guard let firstIndex = seriesVM.currentEpisodes.indices.first else { return }
            let first = seriesVM.currentEpisodes[firstIndex]
            playSeriesEpisode(
                series: series,
                episode: first,
                season: seriesVM.selectedSeason,
                index: firstIndex,
                initialStart: nil
            )
        }
    }

    private func playSeriesEpisode(
        series: SeriesInfo,
        episode: Episode,
        season: String?,
        index: Int,
        initialStart: Double?
    ) {
        let allURLs = StreamPlayer.seriesPlaybackURLs(
            episodeIds: episode.playbackIdentifiers,
            containerExtension: episode.containerExtension,
            directSource: episode.directSource
        )
        guard let _ = allURLs.first else { return }

        isResolvingPlayback = true
        Task {
            let resolvedURLs = await PlaybackResolver.shared.resolve(candidates: allURLs)
            isResolvingPlayback = false
            guard let finalURL = resolvedURLs.first else { return }
            
            let apiDuration = episode.info?.durationSecs.map(Double.init)
            onWatch(
                finalURL,
                resolvedURLs,
                initialStart,
                apiDuration,
                trackingContext(for: series, episode: episode, season: season, index: index),
                playbackEndedCallback(forEpisodeAt: index, season: season, series: series)
            )
        }
    }

    private func trackingContext(
        for series: SeriesInfo,
        episode: Episode,
        season: String?,
        index: Int
    ) -> PlaybackProgressContext {
        let nextEpisodeInfo = nextEpisode(after: index, in: season).map {
            PlaybackNextEpisode(
                episodeId: $0.episode.id,
                title: $0.episode.title,
                seasonNumber: $0.season,
                episodeNumber: $0.episode.episodeNum
            )
        }

        return .series(
            seriesId: series.seriesId,
            seriesName: series.name,
            poster: series.cover,
            episode: episode,
            seasonNumber: season,
            nextEpisode: nextEpisodeInfo
        )
    }

    private func playbackEndedCallback(forEpisodeAt index: Int, season: String?, series: SeriesInfo) -> (() -> Void)? {
        guard let next = nextEpisode(after: index, in: season) else {
            return nil
        }
        let nextURLs = StreamPlayer.seriesPlaybackURLs(
            episodeIds: next.episode.playbackIdentifiers,
            containerExtension: next.episode.containerExtension,
            directSource: next.episode.directSource
        )
        guard let nextURL = nextURLs.first else { return nil }

        return {
            let apiDuration = next.episode.info?.durationSecs.map(Double.init)
            onWatch(
                nextURL,
                nextURLs,
                0,
                apiDuration,
                trackingContext(for: series, episode: next.episode, season: next.season, index: next.index),
                playbackEndedCallback(forEpisodeAt: next.index, season: next.season, series: series)
            )
        }
    }

    private func nextEpisode(after index: Int, in season: String?) -> (episode: Episode, season: String, index: Int)? {
        guard let season else { return nil }
        let currentEpisodes = sortedEpisodes(for: season)
        let nextIndex = index + 1
        if currentEpisodes.indices.contains(nextIndex) {
            return (currentEpisodes[nextIndex], season, nextIndex)
        }

        guard let seasonIndex = seriesVM.seasons.firstIndex(of: season) else { return nil }
        let nextSeasonIndex = seasonIndex + 1
        guard seriesVM.seasons.indices.contains(nextSeasonIndex) else { return nil }

        let nextSeason = seriesVM.seasons[nextSeasonIndex]
        let nextSeasonEpisodes = sortedEpisodes(for: nextSeason)
        guard let first = nextSeasonEpisodes.first else { return nil }
        return (first, nextSeason, 0)
    }

    private func findEpisodeLocation(episodeId: String) -> (episode: Episode, season: String, index: Int)? {
        for season in seriesVM.seasons {
            let episodes = sortedEpisodes(for: season)
            if let index = episodes.firstIndex(where: { $0.id == episodeId }) {
                return (episodes[index], season, index)
            }
        }
        return nil
    }

    private func sortedEpisodes(for season: String) -> [Episode] {
        let episodes = seriesVM.episodesBySeason[season] ?? []
        return episodes.sorted { ($0.episodeNum ?? 0) < ($1.episodeNum ?? 0) }
    }

    private func normalizedTrailerURL(_ raw: String?) -> URL? {
        guard var raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
            return URL(string: raw)
        }
        if raw.hasPrefix("www.") {
            raw = "https://\(raw)"
            return URL(string: raw)
        }
        return URL(string: "https://www.youtube.com/watch?v=\(raw)")
    }

    private func normalizedImageURL(_ raw: String?) -> URL? {
        guard var value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }

        if value.hasPrefix("\\/") {
            value = value.replacingOccurrences(of: "\\/", with: "/")
        }

        if value.hasPrefix("//") {
            value = "https:\(value)"
        }

        if value.hasPrefix("/") {
            let base = APIClient.shared.streamBase.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            value = "\(base)\(value)"
        }

        if value.hasPrefix("http://") {
            value = "https://" + String(value.dropFirst("http://".count))
        }

        if !value.hasPrefix("http://") && !value.hasPrefix("https://") && value.contains(".") {
            value = "https://\(value)"
        }

        return URL(string: value)
    }

    private func extractYear(from raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if let range = raw.range(of: #"(19|20)\d{2}"#, options: .regularExpression) {
            return String(raw[range])
        }
        return raw
    }
}
