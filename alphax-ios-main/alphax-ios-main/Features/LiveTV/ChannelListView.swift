import SwiftUI

struct ChannelListView: View {
    @Environment(\.layoutMetrics) private var layout

    let streams: [LiveStream]
    let selected: LiveStream?
    let onSelect: (LiveStream) -> Void
    var isFavorite: (LiveStream) -> Bool = { _ in false }
    var onToggleFavorite: (LiveStream) -> Void = { _ in }
    var fullWidth: Bool = false

    private var listWidth: CGFloat {
        if fullWidth { return .infinity }
        switch layout.deviceClass {
        case .iPhone: return 240
        case .iPad: return 320
        case .tv: return 420
        }
    }

    var body: some View {
        let content = ScrollView(showsIndicators: false) {
            if streams.isEmpty {
                VStack(spacing: AlphaXSpacing.sm) {
                    Text(String(localized: "live.select"))
                        .font(.alphaXBody)
                        .foregroundColor(.white.opacity(0.7))
                    Text(String(localized: "live.no_channels"))
                        .font(.alphaXCaption)
                        .foregroundColor(.white.opacity(0.5))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, AlphaXSpacing.lg)
            } else {
                LazyVStack(spacing: AlphaXSpacing.sm) {
                    ForEach(Array(streams.enumerated()), id: \.element.id) { index, stream in
                        let isSelected = selected?.streamId == stream.streamId
                        let favorite = isFavorite(stream)

                        HStack(spacing: AlphaXSpacing.sm) {
                            Button(action: { onSelect(stream) }) {
                                HStack(spacing: AlphaXSpacing.sm) {
                                    Text("\(index + 1)")
                                        .font(.alphaXCaption)
                                        .foregroundColor(.white.opacity(0.7))
                                        .frame(width: layout.channelNumberWidth, alignment: .trailing)

                                    channelLogo(for: stream)

                                    Text(stream.name)
                                        .font(.alphaXBody)
                                        .foregroundColor(isSelected ? .white : .white.opacity(0.9))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                    Spacer()
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .buttonStyle(.plain)

                            Button(action: { onToggleFavorite(stream) }) {
                                Image(systemName: favorite ? "heart.fill" : "heart")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(favorite ? .red : .white.opacity(0.75))
                                    .frame(width: 24, height: 24)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(favorite ? String(localized: "live.remove_favorite_a11y") : String(localized: "live.add_favorite_a11y"))
                        }
                        .padding(.horizontal, AlphaXSpacing.sm)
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
                        .alphaXFocusableCard()
                        #if os(tvOS)
                        .focusable()
                        #endif
                        .accessibilityLabel(stream.name)
                        .accessibilityValue(isSelected ? String(localized: "accessibility.selected") : "")
                    }
                }
                .padding(.horizontal, AlphaXSpacing.sm)
            }
        }

        Group {
            if fullWidth {
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                content.frame(width: listWidth, height: nil).frame(maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder
    private func channelLogo(for stream: LiveStream) -> some View {
        let logoSize: CGFloat = layout.deviceClass == .tv ? 36 : 28
        if let icon = stream.streamIcon,
           let url = URL(string: icon),
           !icon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: logoSize, height: logoSize)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                default:
                    Image(systemName: "tv")
                        .font(.system(size: logoSize * 0.5))
                        .foregroundColor(.white.opacity(0.3))
                        .frame(width: logoSize, height: logoSize)
                }
            }
        } else {
            Image(systemName: "tv")
                .font(.system(size: logoSize * 0.5))
                .foregroundColor(.white.opacity(0.3))
                .frame(width: logoSize, height: logoSize)
        }
    }
}
