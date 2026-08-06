import SwiftUI

struct ContinueWatchingView: View {
    @Environment(\.layoutMetrics) private var layout

    @State private var items: [AlphaXContinueItem] = []
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?

    let onBack: () -> Void
    let onSelectItem: (AlphaXContinueItem) -> Void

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
        .task { await loadItems() }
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

            Image(systemName: "play.circle.fill")
                .foregroundColor(Color.alphaXAccent)
            Text(String(localized: "continue.title"))
                .font(.alphaXH2)
                .foregroundColor(.white)
            if !items.isEmpty {
                Text("(\(items.count))")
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
        if isLoading {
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
                    Task { await loadItems() }
                }
                .font(.alphaXBody)
                .foregroundColor(Color.alphaXAccent)
                Spacer()
            }
        } else if items.isEmpty {
            VStack {
                Spacer()
                Image(systemName: "play.slash")
                    .font(.system(size: layout.iconSize(.large) + 12))
                    .foregroundColor(.white.opacity(0.3))
                Text(String(localized: "continue.empty"))
                    .font(.alphaXBody)
                    .foregroundColor(.white.opacity(0.6))
                Spacer()
            }
        } else {
            ScrollView(showsIndicators: false) {
                LazyVGrid(columns: [
                    GridItem(.adaptive(minimum: layout.gridMinimum), spacing: AlphaXSpacing.lg)
                ], spacing: AlphaXSpacing.lg) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        continueCard(item)
                    }
                }
                .padding()
            }
        }
    }

    private func continueCard(_ item: AlphaXContinueItem) -> some View {
        Button(action: { onSelectItem(item) }) {
            VStack(alignment: .leading, spacing: AlphaXSpacing.xs) {
                ZStack(alignment: .bottom) {
                    AlphaXAsyncImage(
                        url: item.content_poster.flatMap(URL.init(string:)),
                        imageType: .poster
                    )

                    if let progress = item.progress_percent, progress > 0 {
                        GeometryReader { geo in
                            VStack {
                                Spacer()
                                ZStack(alignment: .leading) {
                                    Rectangle()
                                        .fill(Color.white.opacity(0.3))
                                        .frame(height: layout.progressBarHeight)
                                    Rectangle()
                                        .fill(Color.alphaXAccent)
                                        .frame(width: geo.size.width * min(progress / 100.0, 1.0), height: layout.progressBarHeight)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 2))
                            }
                        }
                    }
                }

                Text(item.content_name ?? "-")
                    .font(.alphaXBody)
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                    .lineLimit(2)

                if let progress = item.progress_percent {
                    Text("\(Int(progress))%")
                        .font(.alphaXCaption)
                        .foregroundColor(.white.opacity(0.6))
                }
            }
            .alphaXFocusableCard()
        }
        .buttonStyle(.plain)
    }

    private func loadItems() async {
        isLoading = true
        errorMessage = nil

        items = PlaybackProgressStore.shared.localContinueItems()
        isLoading = false
    }
}
