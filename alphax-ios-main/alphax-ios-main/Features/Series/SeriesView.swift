import SwiftUI

struct SeriesView: View {
    @Environment(\.layoutMetrics) private var layout
    @AppStorage(AppSettingsStore.Keys.contentLayout) private var contentLayoutRaw = ContentLayoutPreference.standard.rawValue

    @ObservedObject var viewModel: SeriesViewModel
    @ObservedObject private var progressStore = PlaybackProgressStore.shared
    @ObservedObject private var newEpisodesTracker = NewEpisodesTracker.shared

    let onBack: () -> Void
    let onSelectSeries: (SeriesInfo) -> Void

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.alphaXBgMid, Color.alphaXBgDark],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            GeometryReader { geo in
                VStack(spacing: 0) {
                    sectionNavBar

                    if let err = viewModel.errorMessage {
                        Text(err)
                            .font(.alphaXCaption)
                            .foregroundColor(.red)
                            .padding(.horizontal)
                            .padding(.top, AlphaXSpacing.xs)
                    }

                    if geo.size.width < 640 {
                        compactContent
                    } else {
                        regularContent
                    }
                }
            }
        }
        .task {
            if viewModel.categories.isEmpty {
                await viewModel.loadCategories()
            } else if viewModel.seriesList.isEmpty {
                await viewModel.loadSeries()
            }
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

            Text(String(localized: "home.series"))
                .font(.alphaXH2)
                .foregroundColor(.white)

            Spacer()

            HStack(spacing: AlphaXSpacing.xs) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: layout.iconSize(.small), weight: .semibold))
                    .foregroundColor(.white.opacity(0.92))
                TextField(String(localized: "series.search"), text: $viewModel.searchText)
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

    private var compactContent: some View {
        VStack(spacing: AlphaXSpacing.sm) {
            compactCategoryRow

            HStack(spacing: AlphaXSpacing.md) {
                Text("\(viewModel.itemCount) itens")
                    .font(.alphaXCaption)
                    .foregroundColor(.white.opacity(0.7))

                Spacer()

                Picker("Sort", selection: $viewModel.sortOrder) {
                    ForEach(SeriesViewModel.SortOrder.allCases, id: \.self) { order in
                        Text(order.localizedLabel).tag(order)
                    }
                }
                #if os(tvOS)
                .pickerStyle(.automatic)
                #else
                .pickerStyle(.menu)
                #endif
                .tint(.white)
            }
            .padding(.horizontal)
            .padding(.top, AlphaXSpacing.sm)

            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    seriesGrid
                        .padding()
                        .id("seriesGridTop")
                }
                .onChange(of: viewModel.selectedCategoryId) { _ in
                    withAnimation { proxy.scrollTo("seriesGridTop", anchor: .top) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var compactCategoryRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AlphaXSpacing.xs) {
                ForEach(viewModel.categories) { category in
                    let isSelected = viewModel.selectedCategoryId == category.id
                    Button {
                        viewModel.selectedCategoryId = category.id
                        Task { await viewModel.loadSeries() }
                    } label: {
                        HStack(spacing: 4) {
                            Text(category.categoryName)
                            if category.id == SeriesViewModel.novidadesId, newEpisodesTracker.newEpisodesCount > 0 {
                                Text("\(newEpisodesTracker.newEpisodesCount)")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(minWidth: 16, minHeight: 16)
                                    .background(Color.alphaXBadge)
                                    .clipShape(Circle())
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.alphaXCaption)
                    .foregroundColor(.white)
                    .padding(.horizontal, AlphaXSpacing.sm)
                    .padding(.vertical, AlphaXSpacing.xs)
                    .background(isSelected ? Color.alphaXAccent.opacity(0.9) : Color.white.opacity(0.14))
                    .clipShape(Capsule())
                }
            }
            .padding(.horizontal)
            .padding(.top, AlphaXSpacing.sm)
        }
    }

    private var regularContent: some View {
        HStack(alignment: .top, spacing: 0) {
            CategorySidebar(
                title: String(localized: "live.categories"),
                items: viewModel.categories,
                selectedId: viewModel.selectedCategoryId,
                itemTitle: { $0.categoryName },
                onSelect: { id in
                    viewModel.selectedCategoryId = id
                    Task { await viewModel.loadSeries() }
                },
                badgeForItem: { id in
                    id == SeriesViewModel.novidadesId ? newEpisodesTracker.newEpisodesCount : nil
                }
            )

            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: AlphaXSpacing.sm) {
                        HStack(spacing: AlphaXSpacing.md) {
                            Text("\(viewModel.itemCount) itens")
                                .font(.alphaXCaption)
                                .foregroundColor(.white.opacity(0.7))
                            Spacer()
                            Picker("Sort", selection: $viewModel.sortOrder) {
                                ForEach(SeriesViewModel.SortOrder.allCases, id: \.self) { order in
                                    Text(order.localizedLabel).tag(order)
                                }
                            }
                            #if os(tvOS)
                            .pickerStyle(.automatic)
                            #else
                            .pickerStyle(.menu)
                            #endif
                            .tint(.white)
                        }
                        .padding(.horizontal, AlphaXSpacing.sm)

                        seriesGrid
                            .padding(.horizontal, AlphaXSpacing.sm)
                    }
                    .padding(.vertical, AlphaXSpacing.md)
                    .id("seriesGridTopRegular")
                }
                .onChange(of: viewModel.selectedCategoryId) { _ in
                    withAnimation { proxy.scrollTo("seriesGridTopRegular", anchor: .top) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var seriesGrid: some View {
        if viewModel.filteredSeries.isEmpty {
            Text(String(localized: viewModel.selectedCategoryId == SeriesViewModel.continueId ? "continue.empty" : viewModel.selectedCategoryId == SeriesViewModel.novidadesId ? "novidades.empty" : "series.empty"))
                .font(.alphaXBody)
                .foregroundColor(.white.opacity(0.6))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: AlphaXSpacing.lg) {
                let preference = ContentLayoutPreference(rawValue: contentLayoutRaw) ?? .standard
                let isContinueCategory = viewModel.selectedCategoryId == SeriesViewModel.continueId
                let isNovidadesCategory = viewModel.selectedCategoryId == SeriesViewModel.novidadesId
                let gridSpacing = preference == .compact ? AlphaXSpacing.sm : AlphaXSpacing.lg
                LazyVGrid(columns: [
                    GridItem(.adaptive(minimum: effectiveGridMinimum), spacing: gridSpacing)
                ], spacing: gridSpacing) {
                    ForEach(viewModel.filteredSeries) { series in
                        seriesCard(series, isContinue: isContinueCategory, isNovidades: isNovidadesCategory)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func seriesCard(_ series: SeriesInfo, isContinue: Bool, isNovidades: Bool = false) -> some View {
        let hasNew = newEpisodesTracker.hasNewEpisodes(seriesId: series.seriesId)
        let card = PosterCard(
            imageURL: series.cover,
            title: series.name,
            rating: (isContinue || isNovidades) ? nil : series.rating,
            action: { onSelectSeries(series) },
            progressPercent: progressStore.progressPercentForSeries(seriesId: series.seriesId, seriesName: series.name),
            subtitle: isContinue
                ? progressStore.continueWatchingSubtitleForSeries(seriesId: series.seriesId, seriesName: series.name)
                : progressStore.lastWatchedEpisodeLabel(seriesId: series.seriesId, seriesName: series.name),
            showCompletionBadge: false,
            showNewBadge: hasNew
        )
        #if os(tvOS)
        card
        #else
        if isContinue {
            card.contextMenu {
                Button(role: .destructive) {
                    progressStore.removeContinueItem(contentId: series.seriesId, contentType: "series")
                    Task { await viewModel.loadSeries() }
                } label: {
                    Label(String(localized: "continue.remove"), systemImage: "trash")
                }
            }
        } else {
            card
        }
        #endif
    }

    private var effectiveGridMinimum: CGFloat {
        let preference = ContentLayoutPreference(rawValue: contentLayoutRaw) ?? .standard
        if preference == .compact {
            return max(100, layout.gridMinimum * 0.65)
        }
        return layout.gridMinimum
    }
}
