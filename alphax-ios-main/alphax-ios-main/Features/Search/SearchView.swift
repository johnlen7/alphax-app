import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct SearchView: View {
    @Environment(\.layoutMetrics) private var layout

    @StateObject private var viewModel = SearchViewModel()
    @FocusState private var isSearchFieldFocused: Bool
    let onBack: () -> Void
    let onSelectMovie: (VodStream) -> Void
    let onSelectSeries: (SeriesInfo) -> Void
    let onSelectChannel: (LiveStream) -> Void

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.alphaXBgMid, Color.alphaXBgDark],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture {
                dismissSearchKeyboard()
            }

            VStack(spacing: 0) {
                navBar
                searchContent
            }
        }
        .preferredColorScheme(.dark)
        .onDisappear {
            viewModel.clearCaches()
        }
    }

    private var navBar: some View {
        HStack(spacing: AlphaXSpacing.md) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.title2)
                    .foregroundColor(.white)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "accessibility.back"))

            Image(systemName: "magnifyingglass")
                .foregroundColor(.white.opacity(0.7))

            TextField(String(localized: "search.placeholder"), text: $viewModel.query)
                .textFieldStyle(.plain)
                .padding(10)
                .background(Color.white.opacity(0.15))
                .foregroundColor(.white)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .frame(maxWidth: layout.deviceClass == .iPhone ? 220 : 360)
                .focused($isSearchFieldFocused)
                .onSubmit {
                    viewModel.triggerSearch()
                }
                #if !os(tvOS)
                .textInputAutocapitalization(.never)
                #endif
        }
        .padding(.horizontal, AlphaXSpacing.md)
        .padding(.vertical, AlphaXSpacing.sm)
        .background(
            Color.alphaXBgDark.opacity(0.5)
                .contentShape(Rectangle())
                .onTapGesture {
                    dismissSearchKeyboard()
                }
        )
    }

    private var searchContent: some View {
        Group {
            if viewModel.isSearching {
                VStack {
                    Spacer()
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(.white)
                    Text(String(localized: "search.searching"))
                        .font(.alphaXBody)
                        .foregroundColor(.white.opacity(0.7))
                    Spacer()
                }
            } else if viewModel.hasResults {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: AlphaXSpacing.xl) {
                        Text("\(viewModel.totalCount) \(String(localized: "search.results"))")
                            .font(.alphaXCaption)
                            .foregroundColor(.white.opacity(0.6))
                            .padding(.horizontal)

                        if !viewModel.vodResults.isEmpty {
                            resultSection(title: String(localized: "home.movies"), icon: "film", count: viewModel.vodResults.count) {
                                movieGrid
                            }
                        }

                        if !viewModel.seriesResults.isEmpty {
                            resultSection(title: String(localized: "home.series"), icon: "play.rectangle", count: viewModel.seriesResults.count) {
                                seriesGrid
                            }
                        }

                        if !viewModel.liveResults.isEmpty {
                            resultSection(title: String(localized: "home.live"), icon: "tv", count: viewModel.liveResults.count) {
                                liveList
                            }
                        }
                    }
                    .padding(.top, AlphaXSpacing.md)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        dismissSearchKeyboard()
                    }
                }
                .dismissSearchKeyboardOnScrollIfAvailable()
            } else {
                emptyState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture {
            dismissSearchKeyboard()
        }
    }

    private var emptyState: some View {
        VStack {
            Spacer()
            Image(systemName: "magnifyingglass")
                .font(.system(size: layout.iconSize(.large) + 20))
                .foregroundColor(.white.opacity(0.3))
            Text(viewModel.query.isEmpty ? String(localized: "search.hint") : String(localized: "search.noresults"))
                .font(.alphaXBody)
                .foregroundColor(.white.opacity(0.6))
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture {
            dismissSearchKeyboard()
        }
    }

    private func resultSection<Content: View>(title: String, icon: String, count: Int, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: AlphaXSpacing.sm) {
            HStack {
                Image(systemName: icon)
                    .foregroundColor(Color.alphaXAccent)
                Text(title)
                    .font(.alphaXH3)
                    .foregroundColor(.white)
                Text("(\(count))")
                    .font(.alphaXCaption)
                    .foregroundColor(.white.opacity(0.6))
            }
            .padding(.horizontal)
            content()
        }
    }

    private var movieGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: layout.gridMinimum), spacing: AlphaXSpacing.lg)], spacing: AlphaXSpacing.lg) {
            ForEach(viewModel.vodResults) { movie in
                PosterCard(
                    imageURL: movie.streamIcon,
                    title: movie.name,
                    rating: movie.rating,
                    action: { onSelectMovie(movie) }
                )
            }
        }
        .padding(.horizontal)
    }

    private var seriesGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: layout.gridMinimum), spacing: AlphaXSpacing.lg)], spacing: AlphaXSpacing.lg) {
            ForEach(viewModel.seriesResults) { series in
                PosterCard(
                    imageURL: series.cover,
                    title: series.name,
                    rating: series.rating,
                    action: { onSelectSeries(series) }
                )
            }
        }
        .padding(.horizontal)
    }

    private var liveList: some View {
        VStack(spacing: AlphaXSpacing.xs) {
            ForEach(viewModel.liveResults) { stream in
                Button(action: { onSelectChannel(stream) }) {
                    HStack {
                        AlphaXAsyncImage(
                            url: stream.streamIcon.flatMap(URL.init(string:)),
                            imageType: .channelIcon
                        )
                        .frame(width: layout.deviceClass == .iPhone ? 40 : (layout.deviceClass == .iPad ? 56 : 72),
                               height: layout.deviceClass == .iPhone ? 40 : (layout.deviceClass == .iPad ? 56 : 72))

                        Text(stream.name)
                            .font(.alphaXBody)
                            .foregroundColor(.white)
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: "play.circle")
                            .foregroundColor(Color.alphaXAccent)
                    }
                    .padding(.horizontal)
                    .padding(.vertical, AlphaXSpacing.xs)
                }
                .buttonStyle(.plain)
                .alphaXFocusableCard()
            }
        }
    }
}

private extension SearchView {
    func dismissSearchKeyboard() {
        isSearchFieldFocused = false
        #if os(iOS)
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
        #endif
    }
}

private extension View {
    @ViewBuilder
    func dismissSearchKeyboardOnScrollIfAvailable() -> some View {
        #if os(iOS)
        if #available(iOS 16.0, *) {
            self.scrollDismissesKeyboard(.immediately)
        } else {
            self
        }
        #else
        self
        #endif
    }
}
