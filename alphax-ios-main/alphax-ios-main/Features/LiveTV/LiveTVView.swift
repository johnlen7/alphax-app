import SwiftUI
#if os(iOS)
import UIKit
#endif

private extension Character {
    var isPrintableASCII: Bool {
        guard let v = asciiValue else { return true }
        return v >= 32 && v < 127
    }
}

private extension View {
    @ViewBuilder
    func applyIf<Content: View>(_ condition: Bool, transform: (Self) -> Content) -> some View {
        if condition {
            transform(self)
        } else {
            self
        }
    }
}

struct LiveTVView: View {
    @Environment(\.layoutMetrics) private var layout

    @ObservedObject var viewModel: LiveTVViewModel
    @State private var showingCategoryList = true
    @State private var favoriteMessage: String?
    @State private var isWatchingFullScreen = false
    @State private var showLiveInfoOverlay = false
    @State private var liveInfoOverlayTask: Task<Void, Never>?

    let onBack: () -> Void

    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(
                    colors: [Color.alphaXBgMid, Color.alphaXBgDark],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                VStack(spacing: 0) {
                    if !isWatchingFullScreen {
                        sectionNavBar

                        if let err = viewModel.errorMessage {
                            Text(err)
                                .font(.alphaXCaption)
                                .foregroundColor(.red)
                                .padding(.horizontal)
                                .padding(.top, AlphaXSpacing.xs)
                        }

                        if let favoriteMessage {
                            Text(favoriteMessage)
                                .font(.alphaXCaption)
                                .foregroundColor(.green)
                                .padding(.horizontal)
                                .padding(.top, AlphaXSpacing.xs)
                        }
                    }

                    if geo.size.width < 640 {
                        compactContent(geo: geo)
                    } else {
                        regularContent(geo: geo)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .task {
            if !viewModel.hasRealCategories {
                await viewModel.loadCategories()
            } else if viewModel.streams.isEmpty {
                await viewModel.loadStreams()
            }
        }
        .onDisappear {
            hideLiveNowNextOverlay()
        }
        .preferredColorScheme(.dark)
    }

    private var sectionNavBar: some View {
        HStack(spacing: AlphaXSpacing.sm) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.title2)
                    .foregroundColor(.white)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "accessibility.back"))

            Text(String(localized: "home.live"))
                .font(.alphaXH2)
                .foregroundColor(.white)

            Spacer()

            HStack(spacing: AlphaXSpacing.xs) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: layout.iconSize(.small), weight: .semibold))
                    .foregroundColor(.white.opacity(0.92))
                TextField(String(localized: "live.search"), text: $viewModel.searchText)
                    .textFieldStyle(.plain)
                    .font(.alphaXBody)
                    .foregroundColor(.white)
            }
            .padding(.horizontal, AlphaXSpacing.md)
            .padding(.vertical, AlphaXSpacing.xs)
            .frame(maxWidth: 280)
            .background(Color.black.opacity(0.28))
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.white.opacity(0.3), lineWidth: 1))
        }
        .padding(.vertical, AlphaXSpacing.xs)
        .padding(.horizontal, AlphaXSpacing.lg)
        .background(
            LinearGradient(
                colors: [Color.alphaXBgDark.opacity(0.9), Color.alphaXBgMid.opacity(0.76)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private func compactContent(geo: GeometryProxy) -> some View {
        // 16:9 aspect ratio (width * 9/16) — capped at 54% height so tall phones
        // still leave room for the channel list below. Fullscreen overrides.
        let previewWidth = max(geo.size.width - AlphaXSpacing.md * 2, 200)
        let sixteenNineHeight = previewWidth * 9 / 16
        let maxPreviewHeight = geo.size.height * 0.54
        let resolvedHeight = isWatchingFullScreen
            ? geo.size.height
            : min(max(sixteenNineHeight, 180), maxPreviewHeight)

        return VStack(spacing: isWatchingFullScreen ? 0 : AlphaXSpacing.sm) {
            playerAndEpg(
                playerHeight: resolvedHeight,
                expandToFillHeight: isWatchingFullScreen,
                showEpg: !isWatchingFullScreen,
                epgHeightRange: 60...88,
                epgTopOffset: AlphaXSpacing.xs,
                contentPadding: isWatchingFullScreen ? 0 : AlphaXSpacing.sm,
                isFullScreenMode: isWatchingFullScreen,
                onRequestFullScreen: {
                    withAnimation(.easeInOut(duration: 0.25)) { isWatchingFullScreen = true }
                    showLiveNowNextOverlay()
                },
                onExitFullScreen: {
                    isWatchingFullScreen = false
                    hideLiveNowNextOverlay()
                }
            )

            if !isWatchingFullScreen {
                categoryChipRow
                    .padding(.horizontal, AlphaXSpacing.xs)
                    .padding(.top, AlphaXSpacing.xs)

                compactChannelList
                    .frame(maxHeight: .infinity)
            }
        }
        .padding(.horizontal, isWatchingFullScreen ? 0 : AlphaXSpacing.md)
        .padding(.bottom, isWatchingFullScreen ? 0 : AlphaXSpacing.sm)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea(edges: isWatchingFullScreen ? .all : [])
    }

    private var categoryChipRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AlphaXSpacing.xs) {
                ForEach(viewModel.categories) { category in
                    CategoryChip(
                        title: category.categoryName,
                        count: nil,
                        isSelected: viewModel.selectedCategoryId == category.id,
                        action: {
                            viewModel.selectedCategoryId = category.id
                            Task { await viewModel.loadStreams() }
                        }
                    )
                }
            }
            .padding(.horizontal, AlphaXSpacing.xs)
        }
    }

    private var compactChannelList: some View {
        ChannelListView(
            streams: viewModel.filteredStreams,
            selected: viewModel.selectedStream,
            onSelect: viewModel.selectStream,
            isFavorite: viewModel.isFavorite,
            onToggleFavorite: { stream in
                #if os(iOS)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                #endif
                let isFavoriteNow = viewModel.toggleFavorite(stream)
                showTemporaryFavoriteMessage(
                    isFavoriteNow
                        ? String(localized: "live.favorite_added")
                        : String(localized: "live.favorite_removed")
                )
            },
            fullWidth: true
        )
        .background(Color.alphaXBgMid.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.alphaXCardBorder.opacity(0.6), lineWidth: 1)
        )
    }

    private func regularContent(geo: GeometryProxy) -> some View {
        let isPad = layout.deviceClass == .iPad
        let horizontalPadding = AlphaXSpacing.sm * 2
        let contentWidth = max(geo.size.width - horizontalPadding, 320)
        // Sidebar ~36% width, capped at 420pt so the player never ends up
        // squeezed into <400pt on landscape iPhone (previously allowed 540pt).
        let desiredPanelWidth = min(max(contentWidth * 0.36, 300), 420)
        let minPreviewWidth: CGFloat = 420
        let safePanelWidth = min(
            desiredPanelWidth,
            max(contentWidth - minPreviewWidth - AlphaXSpacing.sm, 280)
        )

        // Player at 16:9 capped by available height to keep EPG visible below.
        let previewMaxHeight = isWatchingFullScreen
            ? geo.size.height
            : (isPad ? geo.size.height * 0.62 : geo.size.height * 0.72)
        let previewWidth = max(contentWidth - safePanelWidth - AlphaXSpacing.sm, 280)
        let sixteenNineHeight = previewWidth * 9 / 16
        let resolvedHeight = isWatchingFullScreen
            ? geo.size.height
            : min(max(sixteenNineHeight, isPad ? 260 : 180), previewMaxHeight)

        return HStack(alignment: .top, spacing: isWatchingFullScreen ? 0 : AlphaXSpacing.sm) {
            playerAndEpg(
                playerHeight: resolvedHeight,
                expandToFillHeight: true,
                showEpg: !isWatchingFullScreen,
                epgHeightRange: 80...140,
                epgTopOffset: isPad ? AlphaXSpacing.md : AlphaXSpacing.sm,
                contentPadding: isWatchingFullScreen ? 0 : AlphaXSpacing.sm,
                isFullScreenMode: isWatchingFullScreen,
                onRequestFullScreen: {
                    withAnimation(.easeInOut(duration: 0.25)) { isWatchingFullScreen = true }
                    showLiveNowNextOverlay()
                },
                onExitFullScreen: {
                    isWatchingFullScreen = false
                    hideLiveNowNextOverlay()
                }
            )
            .frame(maxWidth: .infinity, alignment: .topLeading)

            channelPanel(fullWidth: false)
                .frame(width: isWatchingFullScreen ? 0 : safePanelWidth)
                .opacity(isWatchingFullScreen ? 0 : 1)
                .allowsHitTesting(!isWatchingFullScreen)
                .clipped()
        }
        .padding(.horizontal, isWatchingFullScreen ? 0 : AlphaXSpacing.sm)
        .padding(.bottom, isWatchingFullScreen ? 0 : AlphaXSpacing.sm)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea(edges: isWatchingFullScreen ? .all : [])
    }

    private func channelPanel(fullWidth: Bool) -> some View {
        VStack(spacing: AlphaXSpacing.sm) {
            HStack(spacing: AlphaXSpacing.sm) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showingCategoryList.toggle()
                    }
                } label: {
                    HStack(spacing: AlphaXSpacing.xs) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: layout.iconSize(.small), weight: .semibold))
                        Text(showingCategoryList ? String(localized: "live.channels_toggle") : String(localized: "live.categories_toggle"))
                    }
                }
                .buttonStyle(.plain)
                .font(.alphaXBodyBold)
                .foregroundColor(.white)

                Spacer()

                if !showingCategoryList {
                    Text(viewModel.selectedCategoryName.uppercased())
                        .font(.alphaXCaption)
                        .foregroundColor(.white.opacity(0.8))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, AlphaXSpacing.md)
            .padding(.top, AlphaXSpacing.sm)

            if viewModel.categories.isEmpty {
                if viewModel.isLoading {
                    VStack {
                        Spacer()
                        ProgressView()
                            .tint(.white)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: AlphaXSpacing.sm) {
                        Spacer()
                        Button(String(localized: "live.retry")) {
                            Task { await viewModel.loadCategories() }
                        }
                        .buttonStyle(.plain)
                        .font(.alphaXBodyBold)
                        .foregroundColor(.white)
                        .padding(.horizontal, AlphaXSpacing.md)
                        .padding(.vertical, AlphaXSpacing.xs)
                        .background(Color.alphaXAccent)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if showingCategoryList {
                categoryList
            } else {
                ChannelListView(
                    streams: viewModel.filteredStreams,
                    selected: viewModel.selectedStream,
                    onSelect: viewModel.selectStream,
                    isFavorite: viewModel.isFavorite,
                    onToggleFavorite: { stream in
                        #if os(iOS)
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        #endif
                        let isFavoriteNow = viewModel.toggleFavorite(stream)
                        if isFavoriteNow {
                            showTemporaryFavoriteMessage(String(localized: "live.favorite_added"))
                        } else {
                            showTemporaryFavoriteMessage(String(localized: "live.favorite_removed"))
                        }
                    },
                    fullWidth: true
                )
            }
        }
        .padding(.bottom, AlphaXSpacing.sm)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.alphaXBgMid.opacity(0.7))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.alphaXCardBorder.opacity(0.8), lineWidth: 1)
        )
    }

    private var categoryList: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(spacing: AlphaXSpacing.sm) {
                ForEach(viewModel.categories) { category in

                    let isSelected = viewModel.selectedCategoryId == category.id

                    Button(action: {
                        viewModel.selectedCategoryId = category.id
                        showingCategoryList = false
                        Task { await viewModel.loadStreams() }
                    }) {
                        HStack {
                            Text(category.categoryName)
                                .font(.alphaXBody)
                                .foregroundColor(isSelected ? .white : .white.opacity(0.85))
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, AlphaXSpacing.md)
                        .frame(minHeight: layout.deviceClass == .tv ? 66 : 48)
                        .background(
                            isSelected
                                ? LinearGradient(colors: [Color.alphaXLoginGrad2, Color.alphaXSelectGrad], startPoint: .leading, endPoint: .trailing)
                                : LinearGradient(colors: [Color.alphaXListItemBg.opacity(0.5), Color.alphaXListItemBg.opacity(0.3)], startPoint: .leading, endPoint: .trailing)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(isSelected ? Color.clear : Color.alphaXListItemBg, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, AlphaXSpacing.sm)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func playerAndEpg(
        playerHeight: CGFloat,
        expandToFillHeight: Bool,
        showEpg: Bool,
        epgHeightRange: ClosedRange<CGFloat>,
        epgTopOffset: CGFloat,
        contentPadding: CGFloat,
        isFullScreenMode: Bool,
        onRequestFullScreen: @escaping () -> Void,
        onExitFullScreen: @escaping () -> Void
    ) -> some View {
        let isPhone = layout.deviceClass == .iPhone
        let content = VStack(spacing: AlphaXSpacing.md) {
            if let stream = viewModel.selectedStream {
                let allURLs = viewModel.selectedStreamPlaybackURLs
                if DemoCatalog.isDemoStreamId(stream.streamId) {
                    DemoPlayerView(
                        title: stream.name,
                        isLive: true,
                        onDismiss: isFullScreenMode ? onExitFullScreen : nil
                    )
                    .frame(height: isFullScreenMode ? nil : playerHeight)
                    .frame(maxWidth: isFullScreenMode ? .infinity : nil,
                           maxHeight: isFullScreenMode ? .infinity : nil)
                    .clipShape(RoundedRectangle(cornerRadius: isFullScreenMode ? 0 : 12))
                    .ignoresSafeArea(edges: isFullScreenMode ? .all : [])
                } else if let url = allURLs.first {
                    ZStack(alignment: .bottom) {
                        VideoPlayerView(
                            url: url,
                            candidateURLs: allURLs,
                            title: stream.name,
                            isFullScreen: isFullScreenMode,
                            isLive: true,
                            playTrigger: viewModel.streamPlayToken,
                            onDismiss: isFullScreenMode ? onExitFullScreen : nil
                        )
                        #if !os(tvOS)
                        .simultaneousGesture(
                            TapGesture().onEnded {
                                guard isFullScreenMode else { return }
                                showLiveNowNextOverlay()
                            }
                        )
                        #endif
                        #if os(tvOS)
                        .onPlayPauseCommand {
                            guard isFullScreenMode else { return }
                            showLiveNowNextOverlay()
                        }
                        #endif
                        .id(viewModel.streamReloadToken)
                        .frame(height: isFullScreenMode ? nil : playerHeight)
                        .frame(maxWidth: isFullScreenMode ? .infinity : nil,
                               maxHeight: isFullScreenMode ? .infinity : nil)
                        .clipShape(RoundedRectangle(cornerRadius: isFullScreenMode ? 0 : 12))
                        .ignoresSafeArea(edges: isFullScreenMode ? .all : [])

                        if isFullScreenMode && showLiveInfoOverlay {
                            VStack(spacing: 0) {
                                Spacer()
                                liveNowNextOverlay(stream: stream)
                            }
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                        }
                    }
                } else {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.black.opacity(0.5))
                        .frame(height: playerHeight)
                        .overlay(
                            Text(String(localized: "live.select"))
                                .foregroundColor(.white.opacity(0.6))
                        )
                }
            } else {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.black.opacity(0.5))
                    .frame(height: playerHeight)
                    .overlay(
                        Text(String(localized: "live.select"))
                            .foregroundColor(.white.opacity(0.6))
                    )
            }

            if showEpg, let stream = viewModel.selectedStream {
                let isFavorite = viewModel.isFavorite(stream)
                HStack(alignment: .center, spacing: AlphaXSpacing.sm) {
                    Text(stream.name)
                        .font(isPhone ? .alphaXBody : .alphaXH3)
                        .foregroundColor(.white)
                        .lineLimit(1)

                    Spacer(minLength: AlphaXSpacing.xs)

                    HStack(spacing: AlphaXSpacing.xs) {
                        Button(isFavorite ? String(localized: "live.favorite_label") : String(localized: "live.add_favorite_label")) {
                            #if os(iOS)
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            #endif
                            let isFavoriteNow = viewModel.toggleFavorite(stream)
                            if isFavoriteNow {
                                showTemporaryFavoriteMessage(String(localized: "live.favorite_added"))
                            } else {
                                showTemporaryFavoriteMessage(String(localized: "live.favorite_removed"))
                            }
                        }
                        .font(.alphaXCaption)
                        .foregroundColor(.white)
                        .padding(.horizontal, AlphaXSpacing.sm)
                        .padding(.vertical, AlphaXSpacing.xs)
                        .background(isFavorite ? Color.green.opacity(0.5) : Color.alphaXAccent.opacity(0.9))
                        .clipShape(Capsule())

                        Button(String(localized: "live.watch_now")) {
                            onRequestFullScreen()
                        }
                        .font(.alphaXCaption)
                        .foregroundColor(.white)
                        .padding(.horizontal, AlphaXSpacing.sm)
                        .padding(.vertical, AlphaXSpacing.xs)
                        .background(Color.red.opacity(0.86))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            if showEpg {
                EPGView(
                    programmes: viewModel.epg,
                    channelName: nil,
                    heightRange: epgHeightRange
                )
                .padding(.top, epgTopOffset)
            }
        }
        .padding(contentPadding)
        .frame(maxWidth: .infinity)
        .onChange(of: viewModel.selectedStream?.streamId) { _ in
            guard isFullScreenMode else { return }
            showLiveNowNextOverlay()
        }
        .onChange(of: isFullScreenMode) { enabled in
            if enabled {
                showLiveNowNextOverlay()
            } else {
                hideLiveNowNextOverlay()
            }
        }
        .onChange(of: viewModel.epg.count) { newCount in
            if isFullScreenMode && newCount > 0 && !showLiveInfoOverlay {
                showLiveNowNextOverlay()
            }
        }

        if expandToFillHeight {
            content.frame(maxHeight: .infinity)
        } else {
            content
        }
    }

    private func showLiveNowNextOverlay() {
        guard isWatchingFullScreen else { return }

        liveInfoOverlayTask?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) {
            showLiveInfoOverlay = true
        }
        liveInfoOverlayTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                showLiveInfoOverlay = false
            }
        }
    }

    private func hideLiveNowNextOverlay() {
        liveInfoOverlayTask?.cancel()
        liveInfoOverlayTask = nil
        withAnimation(.easeInOut(duration: 0.2)) {
            showLiveInfoOverlay = false
        }
    }

    private func liveNowNextOverlay(stream: LiveStream) -> some View {
        let nowNext = viewModel.currentAndNextProgramme()
        let sortedProgrammes = viewModel.epg.sorted {
            ($0.start ?? "") < ($1.start ?? "")
        }

        return VStack(alignment: .leading, spacing: AlphaXSpacing.xs) {
            HStack(spacing: AlphaXSpacing.sm) {
                if let icon = stream.streamIcon,
                   let url = URL(string: icon),
                   !icon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 36, height: 36)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        default:
                            EmptyView()
                        }
                    }
                }
                Text(stream.name)
                    .font(layout.deviceClass == .tv ? .alphaXBodyBold : .alphaXBody)
                    .foregroundColor(.white)
                    .lineLimit(1)
                Spacer(minLength: AlphaXSpacing.sm)
            }

            if !sortedProgrammes.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: AlphaXSpacing.sm) {
                        ForEach(sortedProgrammes) { programme in
                            epgProgrammeCard(
                                programme: programme,
                                isCurrent: programme.id == nowNext.current?.id
                            )
                        }
                    }
                    .padding(.horizontal, AlphaXSpacing.xs)
                }
                .frame(height: 54)
            } else if viewModel.isEpgLoading {
                HStack(spacing: AlphaXSpacing.xs) {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(0.7)
                    Text(String(localized: "epg.loading"))
                        .font(.alphaXCaption)
                        .foregroundColor(.white.opacity(0.7))
                        .lineLimit(1)
                }
            } else {
                Text(String(localized: "epg.no_schedule"))
                    .font(.alphaXCaption)
                    .foregroundColor(.yellow.opacity(0.95))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, AlphaXSpacing.lg)
        .padding(.top, AlphaXSpacing.sm)
        .padding(.bottom, AlphaXSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.black.opacity(0.85)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private func epgProgrammeCard(programme: EpgProgramme, isCurrent: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(viewModel.formattedProgrammeTimeRange(programme) ?? "")
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.white.opacity(0.7))
            Text(programme.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "—")
                .font(.alphaXCaption)
                .foregroundColor(.white)
                .lineLimit(2)
        }
        .padding(.horizontal, AlphaXSpacing.sm)
        .padding(.vertical, AlphaXSpacing.xs)
        .frame(minWidth: 120, maxWidth: 200, alignment: .leading)
        .background(isCurrent ? Color.alphaXAccent.opacity(0.3) : Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isCurrent ? Color.alphaXAccent.opacity(0.5) : Color.clear, lineWidth: 1)
        )
    }

    private func showTemporaryFavoriteMessage(_ message: String) {
        withAnimation(.easeIn(duration: 0.15)) {
            favoriteMessage = message
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            withAnimation(.easeOut(duration: 0.4)) {
                favoriteMessage = nil
            }
        }
    }
}

struct EPGView: View {
    @Environment(\.layoutMetrics) private var layout
    @AppStorage(AppSettingsStore.Keys.timeFormat) private var timeFormatRaw = TimeFormatPreference.twentyFour.rawValue

    let programmes: [EpgProgramme]
    let channelName: String?
    var heightRange: ClosedRange<CGFloat> = 120...220

    var body: some View {
        VStack(alignment: .leading, spacing: AlphaXSpacing.sm) {
            if let channelName, !channelName.isEmpty {
                Text(channelName)
                    .font(layout.deviceClass == .iPhone ? .alphaXBody : .alphaXH3)
                    .foregroundColor(.white)
                    .lineLimit(1)
            }

            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: AlphaXSpacing.sm) {
                    if programmes.isEmpty {
                        Text(String(localized: "epg.no_schedule"))
                            .font(layout.deviceClass == .iPhone ? .alphaXCaption : .alphaXBody)
                            .foregroundColor(.yellow)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, AlphaXSpacing.sm)
                            .padding(.vertical, AlphaXSpacing.xs)
                    } else {
                        ForEach(Array(programmes.prefix(12))) { programme in
                            Text(programmeLine(programme))
                                .font(layout.deviceClass == .iPhone ? .alphaXCaption : .alphaXBody)
                                .foregroundColor(.white)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, AlphaXSpacing.sm)
                                .padding(.vertical, AlphaXSpacing.xs)
                                .background(Color.alphaXListItemBg.opacity(0.4))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.alphaXListItemBg, lineWidth: 1))
                        }
                    }
                }
            }
            .frame(minHeight: heightRange.lowerBound, maxHeight: heightRange.upperBound)
        }
        .padding(.horizontal, AlphaXSpacing.sm)
        .padding(.vertical, AlphaXSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.black.opacity(0.26))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func programmeLine(_ programme: EpgProgramme) -> String {
        let title = (programme.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let safeTitle = title.isEmpty ? "Programa" : title
        if let date = resolvedDate(for: programme) {
            return "\(Self.outputDateFormatter.string(from: date)) - \(Self.outputFormatter24h.string(from: date)) - \(safeTitle)"
        }
        return "--/-- - --:-- - \(safeTitle)"
    }

    // Tries `start` string first, then `start_timestamp` as Unix epoch fallback.
    private func resolvedDate(for programme: EpgProgramme) -> Date? {
        if let start = programme.start, let date = parseEPGDate(from: start) {
            return date
        }
        if let tsString = programme.startTimestamp, let ts = TimeInterval(tsString.trimmingCharacters(in: .whitespaces)) {
            return Date(timeIntervalSince1970: ts)
        }
        return nil
    }

    private func parseEPGDate(from value: String) -> Date? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }

        if let cached = Self.parsedDateCache.object(forKey: trimmed as NSString) {
            return cached as Date
        }

        for formatter in Self.inputFormatters {
            if let date = formatter.date(from: trimmed) {
                Self.parsedDateCache.setObject(date as NSDate, forKey: trimmed as NSString)
                return date
            }
        }

        // Last resort: plain Unix timestamp in the start field
        if let ts = TimeInterval(trimmed), ts > 0 {
            let date = Date(timeIntervalSince1970: ts)
            Self.parsedDateCache.setObject(date as NSDate, forKey: trimmed as NSString)
            return date
        }

        return nil
    }

    private static let inputFormats = [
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

    private static let outputFormatter24h: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let outputDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateFormat = "dd/MM"
        return formatter
    }()

    private static let outputFormatter12h: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateFormat = "h:mm a"
        return formatter
    }()

    private static let inputFormatters: [DateFormatter] = inputFormats.map { format in
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = format
        return formatter
    }

    private static let parsedDateCache = NSCache<NSString, NSDate>()
}

// MARK: - DemoPlayerView (inlined; rendered in place of VideoPlayerView for
// items belonging to DemoCatalog — no network, no decoding).

struct DemoPlayerView: View {
    let title: String
    let isLive: Bool
    let onDismiss: (() -> Void)?

    @State private var pulse: Bool = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.alphaXBgDark, Color.alphaXBgMid, Color.alphaXBgDark],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            RadialGradient(
                colors: [Color.alphaXAccent.opacity(0.28), .clear],
                center: .topLeading,
                startRadius: 20,
                endRadius: 420
            )
            .ignoresSafeArea()
            .blendMode(.plusLighter)

            GeometryReader { geo in
                Path { path in
                    path.move(to: CGPoint(x: 0, y: geo.size.height * 0.7))
                    path.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height * 0.45))
                    path.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height))
                    path.addLine(to: CGPoint(x: 0, y: geo.size.height))
                }
                .fill(Color.white.opacity(0.03))
            }
            .ignoresSafeArea()

            VStack(spacing: AlphaXSpacing.lg) {
                Spacer()

                Image(systemName: isLive ? "antenna.radiowaves.left.and.right" : "play.rectangle.fill")
                    .font(.system(size: 52, weight: .regular))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.alphaXAccent, Color.alphaXGold.opacity(0.85)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .shadow(color: Color.alphaXAccent.opacity(0.45), radius: 18, x: 0, y: 8)

                if isLive {
                    HStack(spacing: AlphaXSpacing.xs) {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 9, height: 9)
                            .opacity(pulse ? 0.35 : 1.0)
                        Text(DemoCatalog.demoLiveBadge)
                            .font(.system(size: 13, weight: .heavy, design: .rounded))
                            .tracking(1.2)
                            .foregroundColor(.white)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Color.red.opacity(0.22))
                    .overlay(
                        RoundedRectangle(cornerRadius: 999)
                            .stroke(Color.red.opacity(0.75), lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 999))
                }

                Text(title)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.75)
                    .padding(.horizontal, AlphaXSpacing.xl)

                Text(String(localized: "demo.player.description"))
                    .font(.alphaXBody)
                    .foregroundColor(.white.opacity(0.72))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, AlphaXSpacing.xl)

                Spacer()
            }
            .frame(maxWidth: 640)

            if let onDismiss {
                VStack {
                    HStack {
                        Spacer()
                        Button(action: onDismiss) {
                            Image(systemName: "xmark")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(12)
                                .background(Color.black.opacity(0.55))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(String(localized: "accessibility.close")))
                        .padding(.trailing, AlphaXSpacing.lg)
                        .padding(.top, AlphaXSpacing.lg)
                    }
                    Spacer()
                }
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(isLive ? DemoCatalog.demoLiveBadge : ""))
    }
}

// MARK: - CategoryChip (inlined; pill used above the channel list to switch
// categories without a modal).

struct CategoryChip: View {
    let title: String
    let count: Int?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .bold : .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if let count, count > 0 {
                    Text("\(count)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundColor(.white.opacity(isSelected ? 0.85 : 0.55))
                }
            }
            .foregroundColor(isSelected ? .white : .white.opacity(0.72))
            .padding(.horizontal, AlphaXSpacing.md)
            .frame(height: 36)
            .background(
                Group {
                    if isSelected {
                        LinearGradient(
                            colors: [Color.alphaXLoginGrad1, Color.alphaXLoginGrad2],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    } else {
                        Color.white.opacity(0.06)
                    }
                }
            )
            .clipShape(Capsule())
            .overlay(
                Capsule().stroke(
                    isSelected ? Color.white.opacity(0.18) : Color.white.opacity(0.08),
                    lineWidth: 1
                )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - ChannelPlaceholderIcon (inlined; brand-matched fallback when a
// provider doesn't supply a logo/poster).

struct ChannelPlaceholderIcon: View {
    enum Kind { case live, movie, series }

    var kind: Kind = .live
    var cornerRadius: CGFloat = 8

    private var symbol: String {
        switch kind {
        case .live: return "antenna.radiowaves.left.and.right"
        case .movie: return "film"
        case .series: return "play.tv"
        }
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.alphaXBgMid, Color.alphaXAccent.opacity(0.35)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.white.opacity(0.95), Color.alphaXGold.opacity(0.85)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(Color.white.opacity(0.06), lineWidth: 1)
        )
    }
}
