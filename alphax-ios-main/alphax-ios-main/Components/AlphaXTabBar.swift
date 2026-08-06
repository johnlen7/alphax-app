import SwiftUI

enum MainTab: String, CaseIterable {
    case home
    case live
    case movies
    case series
    case search
}

struct AlphaXTabBar: View {
    @Environment(\.layoutMetrics) private var layout

    let selected: MainTab
    @Binding var searchText: String
    let searchPlaceholder: String
    let onSelect: (MainTab) -> Void

    var body: some View {
        VStack(spacing: layout.deviceClass == .tv ? AlphaXSpacing.sm : AlphaXSpacing.xs) {
            tabsRow

            if layout.deviceClass == .tv {
                regularUtilityRow
            }
        }
        .padding(.vertical, layout.deviceClass == .tv ? AlphaXSpacing.sm : AlphaXSpacing.xs)
        .padding(.horizontal, AlphaXSpacing.lg)
        .background(
            LinearGradient(
                colors: [Color.alphaXBgDark.opacity(0.9), Color.alphaXBgMid.opacity(0.76)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private var tabsRow: some View {
        HStack(spacing: layout.deviceClass == .iPhone ? AlphaXSpacing.xs : AlphaXSpacing.sm) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: AlphaXSpacing.xs) {
                    ForEach(topTabs, id: \.self) { tab in
                        Button(action: { onSelect(tab) }) {
                            Text(tabTitle(tab))
                                .font(.system(size: layout.deviceClass == .iPhone ? 14 : 16, weight: .semibold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                                .padding(.horizontal, layout.deviceClass == .iPhone ? 10 : 12)
                                .padding(.vertical, layout.deviceClass == .iPhone ? 8 : 9)
                                .background(
                                    Group {
                                        if selected == tab {
                                            Capsule()
                                                .fill(
                                                    LinearGradient(
                                                        colors: [Color.alphaXGold, Color.alphaXGoldGlow],
                                                        startPoint: .leading,
                                                        endPoint: .trailing
                                                    )
                                                )
                                        } else {
                                            Capsule()
                                                .fill(Color.white.opacity(0.1))
                                        }
                                    }
                                )
                                .overlay(
                                    Capsule()
                                        .stroke(
                                            selected == tab ? Color.white.opacity(0.24) : Color.white.opacity(0.18),
                                            lineWidth: 1
                                        )
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 1)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if layout.deviceClass == .iPhone {
                Image("logo_alphax")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(minWidth: 34, idealWidth: 40, maxWidth: 52)

                searchField(maxWidth: .infinity)
                    .frame(minWidth: 120, idealWidth: 168, maxWidth: 220)
            } else if layout.deviceClass == .iPad {
                searchField(maxWidth: .infinity)
                    .frame(minWidth: 180, idealWidth: 260, maxWidth: 360)

                Image("logo_alphax")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(minWidth: 52, idealWidth: 64, maxWidth: 84)
            }
        }
    }

    private var regularUtilityRow: some View {
        HStack(spacing: AlphaXSpacing.md) {
            searchField(maxWidth: .infinity)
                .frame(minWidth: 220, idealWidth: 340, maxWidth: 520)
            Spacer(minLength: 0)
            Image("logo_alphax")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 88)
                .padding(.trailing, AlphaXSpacing.xs)
        }
    }

    private func searchField(maxWidth: CGFloat) -> some View {
        HStack(spacing: AlphaXSpacing.xs) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: layout.iconSize(.small), weight: .semibold))
                .foregroundColor(.white.opacity(0.92))

            TextField(searchPlaceholder, text: $searchText)
                .textFieldStyle(.plain)
                .font(.alphaXBody)
                .foregroundColor(.white)
        }
        .padding(.horizontal, AlphaXSpacing.md)
        .padding(.vertical, AlphaXSpacing.xs)
        .frame(maxWidth: maxWidth)
        .background(Color.black.opacity(0.28))
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .stroke(Color.white.opacity(0.3), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 22))
    }

    private func tabTitle(_ tab: MainTab) -> String {
        switch tab {
        case .home: return String(localized: "home.title")
        case .live: return String(localized: "home.live")
        case .movies: return String(localized: "home.movies")
        case .series: return String(localized: "home.series")
        case .search: return String(localized: "home.search")
        }
    }

    private var topTabs: [MainTab] {
        [.home, .live, .movies, .series]
    }
}
