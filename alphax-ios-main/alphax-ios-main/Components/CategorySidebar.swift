import SwiftUI

struct CategorySidebar<T: Identifiable>: View where T.ID: CustomStringConvertible {
    @Environment(\.layoutMetrics) private var layout

    let title: String
    let items: [T]
    let selectedId: T.ID?
    let itemTitle: (T) -> String
    let onSelect: (T.ID) -> Void
    var badgeForItem: ((T.ID) -> Int?)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: AlphaXSpacing.sm) {
            Text(title)
                .font(.alphaXH3)
                .foregroundColor(.white)
                .padding(.horizontal, AlphaXSpacing.md)
                .padding(.top, AlphaXSpacing.md)
                .minimumScaleFactor(0.8)

            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: AlphaXSpacing.sm) {
                    ForEach(items) { item in
                        let isSelected = selectedId.map { "\($0)" == "\(item.id)" } ?? false
                        let resolved = resolvedItemLabel(from: itemTitle(item))

                        Button(action: { onSelect(item.id) }) {
                            HStack(spacing: AlphaXSpacing.sm) {
                                if resolved.showFallbackIcon {
                                    Image(systemName: "square.grid.2x2")
                                        .font(.system(size: layout.iconSize(.small), weight: .semibold))
                                        .foregroundColor(isSelected ? .white : .white.opacity(0.72))
                                }

                                Text(resolved.title)
                                    .font(.alphaXBody)
                                    .foregroundColor(isSelected ? .white : .white.opacity(0.8))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)

                                if let badge = badgeForItem?(item.id), badge > 0 {
                                    Text("\(badge)")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(minWidth: 18, minHeight: 18)
                                        .background(Color.alphaXBadge)
                                        .clipShape(Circle())
                                }

                                Spacer()
                            }
                            .padding(.horizontal, AlphaXSpacing.md)
                            .frame(minHeight: layout.deviceClass == .tv ? 66 : 44)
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
                            .alphaXFocusableCard()
                        }
                        .buttonStyle(.plain)
                        #if os(tvOS)
                        .focusable()
                        #endif
                        .accessibilityLabel(resolved.title)
                        .accessibilityValue(isSelected ? String(localized: "accessibility.selected") : "")
                    }
                }
                .padding(.horizontal, AlphaXSpacing.sm)
            }
        }
        .frame(width: layout.sidebarWidth)
        .frame(maxHeight: .infinity)
        .background(Color.alphaXBgMid)
    }

    private func resolvedItemLabel(from raw: String) -> (title: String, showFallbackIcon: Bool) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (raw, false) }

        var scalars: [UnicodeScalar] = []
        var removedIconLikePrefix = false
        var leadingPhase = true

        for scalar in trimmed.unicodeScalars {
            let value = scalar.value
            let isPrivateUse = (0xE000...0xF8FF).contains(value)
                || (0xF0000...0xFFFFD).contains(value)
                || (0x100000...0x10FFFD).contains(value)
            let isReplacement = value == 0xFFFD
            let isZeroWidth = value == 0x200B || value == 0x200C || value == 0x200D || value == 0xFEFF
            let isControl = (0...31).contains(value) || value == 127

            if leadingPhase {
                if isPrivateUse || isReplacement || isZeroWidth || isControl {
                    removedIconLikePrefix = true
                    continue
                }
                if removedIconLikePrefix && CharacterSet.whitespacesAndNewlines.contains(scalar) {
                    continue
                }
                leadingPhase = false
            }

            if isPrivateUse || isReplacement || isZeroWidth || isControl {
                continue
            }
            scalars.append(scalar)
        }

        let cleaned = String(String.UnicodeScalarView(scalars))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (cleaned.isEmpty ? raw : cleaned, removedIconLikePrefix)
    }
}
