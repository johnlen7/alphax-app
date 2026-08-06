import SwiftUI

struct PosterCard: View {
    @Environment(\.layoutMetrics) private var layout

    let imageURL: String?
    let title: String
    let rating: String?
    let action: () -> Void
    var accessibilityLabel: String?
    var progressPercent: Double?
    var subtitle: String?
    var showCompletionBadge: Bool = true
    var showNewBadge: Bool = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: AlphaXSpacing.sm) {
                ZStack(alignment: .topTrailing) {
                    ZStack(alignment: .bottom) {
                        AlphaXAsyncImage(
                            url: imageURL.flatMap(URL.init(string:)),
                            imageType: .poster
                        )
                        .opacity(showCompletionBadge && isCompleted ? 0.55 : 1.0)

                        if let pct = progressPercent, pct > 2 {
                            GeometryReader { geo in
                                VStack {
                                    Spacer()
                                    ZStack(alignment: .leading) {
                                        Rectangle()
                                            .fill(Color.white.opacity(0.3))
                                            .frame(height: 3)
                                        Rectangle()
                                            .fill(showCompletionBadge && isCompleted ? Color.green : Color.alphaXGold)
                                            .frame(width: geo.size.width * min(pct / 100.0, 1.0), height: 3)
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 1.5))
                                }
                            }
                        }
                    }

                    HStack(spacing: 6) {
                        if showNewBadge {
                            Text(String(localized: "novidades.badge"))
                                .font(.system(size: 9, weight: .heavy))
                                .foregroundColor(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(Color.alphaXBadge)
                                .clipShape(Capsule())
                                .shadow(color: .black.opacity(0.5), radius: 2)
                                .padding(6)
                        } else if showCompletionBadge && isCompleted {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.green)
                                .shadow(color: .black.opacity(0.6), radius: 3)
                                .padding(6)
                        }

                        Spacer()

                        if let rating, !rating.isEmpty {
                            Text(rating)
                                .font(.alphaXCaption)
                                .fontWeight(.bold)
                                .foregroundColor(.black)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.alphaXRatingBadge)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                .padding(8)
                        }
                    }
                }

                Text(title)
                    .font(.alphaXBody)
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)

                if let subtitle {
                    Text(subtitle)
                        .font(.alphaXCaption)
                        .foregroundColor(.white.opacity(0.6))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minWidth: layout.posterMinWidth)
            .contentShape(Rectangle())
            .alphaXFocusableCard()
        }
        .buttonStyle(.plain)
        #if os(tvOS)
        .focusable()
        #endif
        .accessibilityLabel(accessibilityLabel ?? "\(title), rating \(rating ?? String(localized: "accessibility.unrated"))")
        .accessibilityHint(String(localized: "accessibility.open_details_hint"))
    }

    private var isCompleted: Bool {
        guard let pct = progressPercent else { return false }
        return pct >= 90
    }
}
