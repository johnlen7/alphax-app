import SwiftUI

struct MoviesView: View {
    @Environment(\.layoutMetrics) private var layout
    @AppStorage(AppSettingsStore.Keys.contentLayout) private var contentLayoutRaw = ContentLayoutPreference.standard.rawValue

    @ObservedObject var viewModel: MoviesViewModel
    @ObservedObject private var progressStore = PlaybackProgressStore.shared

    let onBack: () -> Void
    let onSelectMovie: (VodStream) -> Void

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
            } else if viewModel.movies.isEmpty {
                await viewModel.loadMovies()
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

            Text(String(localized: "home.movies"))
                .font(.alphaXH2)
                .foregroundColor(.white)

            Spacer()

            HStack(spacing: AlphaXSpacing.xs) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: layout.iconSize(.small), weight: .semibold))
                    .foregroundColor(.white.opacity(0.92))
                TextField(String(localized: "movies.search"), text: $viewModel.searchText)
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
        VStack(alignment: .leading, spacing: AlphaXSpacing.md) {
            compactCategoryRow
            topControls
            movieGrid
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                    Task { await viewModel.loadMovies() }
                }
            )

            VStack(alignment: .leading, spacing: AlphaXSpacing.md) {
                topControls
                movieGrid
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var topControls: some View {
        HStack(spacing: AlphaXSpacing.md) {
            Text("\(viewModel.itemCount) itens")
                .font(.alphaXCaption)
                .foregroundColor(.white.opacity(0.7))

            Spacer()

            Picker("Sort", selection: $viewModel.sortOrder) {
                ForEach(MoviesViewModel.SortOrder.allCases, id: \.self) { order in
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
    }

    private var compactCategoryRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AlphaXSpacing.xs) {
                ForEach(viewModel.categories) { category in
                    let isSelected = viewModel.selectedCategoryId == category.id
                    Button(category.categoryName) {
                        viewModel.selectedCategoryId = category.id
                        Task { await viewModel.loadMovies() }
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

    @ViewBuilder
    private var movieGrid: some View {
        if viewModel.filteredMovies.isEmpty {
            Text(String(localized: viewModel.selectedCategoryId == MoviesViewModel.continueId ? "continue.empty" : "movies.empty"))
                .font(.alphaXBody)
                .foregroundColor(.white.opacity(0.6))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: AlphaXSpacing.lg) {
                        let preference = ContentLayoutPreference(rawValue: contentLayoutRaw) ?? .standard
                        let gridSpacing = preference == .compact ? AlphaXSpacing.sm : AlphaXSpacing.lg
                        let isContinueCategory = viewModel.selectedCategoryId == MoviesViewModel.continueId
                        LazyVGrid(columns: [
                            GridItem(.adaptive(minimum: effectiveGridMinimum), spacing: gridSpacing)
                        ], spacing: gridSpacing) {
                            ForEach(viewModel.filteredMovies) { movie in
                                movieCard(movie, isContinue: isContinueCategory)
                            }
                        }
                    }
                    .padding()
                    .id("movieGridTop")
                }
                .onChange(of: viewModel.selectedCategoryId) { _ in
                    withAnimation { proxy.scrollTo("movieGridTop", anchor: .top) }
                }
            }
        }
    }

    @ViewBuilder
    private func movieCard(_ movie: VodStream, isContinue: Bool) -> some View {
        let card = PosterCard(
            imageURL: movie.streamIcon,
            title: movie.name,
            rating: isContinue ? nil : movie.rating,
            action: { onSelectMovie(movie) },
            progressPercent: progressStore.progressPercentForMovie(streamId: movie.streamId),
            subtitle: isContinue ? progressStore.continueWatchingSubtitleForMovie(streamId: movie.streamId) : nil,
            showCompletionBadge: !isContinue
        )
        #if os(tvOS)
        card
        #else
        if isContinue {
            card.contextMenu {
                Button(role: .destructive) {
                    progressStore.removeContinueItem(contentId: String(movie.streamId), contentType: "movie")
                    Task { await viewModel.loadMovies() }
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
