import SwiftUI

struct FavoritesView: View {
    @Environment(\.layoutMetrics) private var layout
    @ObservedObject private var network = NetworkMonitor.shared

    @State private var favorites: [AlphaXFavoriteItem] = []
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?

    let onBack: () -> Void
    let onSelectItem: (AlphaXFavoriteItem) -> Void

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.alphaXBgMid, Color.alphaXBgDark],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                navBar
                content
            }
        }
        .task { await loadFavorites() }
        .preferredColorScheme(.dark)
    }

    private var navBar: some View {
        HStack {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.title2)
                    .foregroundColor(.white)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "accessibility.back"))

            Image(systemName: "heart.fill")
                .foregroundColor(.red)
            Text(String(localized: "favorites.title"))
                .font(.alphaXH2)
                .foregroundColor(.white)
            if !favorites.isEmpty {
                Text("(\(favorites.count))")
                    .font(.alphaXCaption)
                    .foregroundColor(.white.opacity(0.6))
            }
            Spacer()
        }
        .padding()
        .background(Color.alphaXBgDark.opacity(0.5))
    }

    @ViewBuilder
    private var content: some View {
        if !network.isConnected && favorites.isEmpty {
            VStack(spacing: AlphaXSpacing.md) {
                Spacer()
                Image(systemName: "wifi.slash")
                    .font(.system(size: layout.iconSize(.large) + 12))
                    .foregroundColor(.white.opacity(0.3))
                Text(String(localized: "favorites.offline"))
                    .font(.alphaXBody)
                    .foregroundColor(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, AlphaXSpacing.xl)
                Button(String(localized: "favorites.retry")) {
                    Task { await loadFavorites() }
                }
                .font(.alphaXBody)
                .foregroundColor(Color.alphaXAccent)
                Spacer()
            }
        } else if isLoading {
            VStack {
                Spacer()
                ProgressView().progressViewStyle(.circular).tint(.white)
                Spacer()
            }
        } else if let err = errorMessage {
            VStack {
                Spacer()
                Text(err)
                    .font(.alphaXBody)
                    .foregroundColor(.red.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .padding()
                Button(String(localized: "favorites.retry")) {
                    Task { await loadFavorites() }
                }
                .font(.alphaXBody)
                .foregroundColor(Color.alphaXAccent)
                Spacer()
            }
        } else if favorites.isEmpty {
            VStack {
                Spacer()
                Image(systemName: "heart.slash")
                    .font(.system(size: layout.iconSize(.large) + 12))
                    .foregroundColor(.white.opacity(0.3))
                Text(String(localized: "favorites.empty"))
                    .font(.alphaXBody)
                    .foregroundColor(.white.opacity(0.6))
                Spacer()
            }
        } else {
            ScrollView(showsIndicators: false) {
                LazyVGrid(columns: [
                    GridItem(.adaptive(minimum: layout.gridMinimum), spacing: AlphaXSpacing.lg)
                ], spacing: AlphaXSpacing.lg) {
                    ForEach(favorites, id: \.content_id) { item in
                        PosterCard(
                            imageURL: item.content_poster,
                            title: item.content_name ?? "-",
                            rating: nil,
                            action: { onSelectItem(item) }
                        )
                    }
                }
                .padding()
            }
        }
    }

    private func loadFavorites() async {
        isLoading = true
        errorMessage = nil
        favorites = LocalFavoritesStore.all()
        isLoading = false
    }
}
