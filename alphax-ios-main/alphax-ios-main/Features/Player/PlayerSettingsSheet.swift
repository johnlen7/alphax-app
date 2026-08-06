import SwiftUI

#if os(iOS) || os(tvOS)
struct PlayerSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var viewModel: PlayerViewModel
    @Binding var rate: Float

    private let supportedRates: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]

    var body: some View {
        NavigationView {
            List {
                Section(String(localized: "player.settings.speed")) {
                    Picker(String(localized: "player.settings.speed"), selection: $rate) {
                        ForEach(supportedRates, id: \.self) { value in
                            Text(label(for: value)).tag(value)
                        }
                    }
                    #if !os(tvOS)
                    .pickerStyle(.segmented)
                    #endif
                }

                Section(String(localized: "player.subtitle.label")) {
                    trackRow(
                        name: String(localized: "player.subtitle.off"),
                        isSelected: viewModel.selectedSubtitleTrack == nil
                    ) {
                        viewModel.selectSubtitle(nil)
                    }

                    ForEach(viewModel.availableSubtitleTracks) { track in
                        trackRow(name: track.displayName, isSelected: viewModel.selectedSubtitleTrack == track) {
                            viewModel.selectSubtitle(track)
                        }
                    }
                }

                if !viewModel.availableAudioTracks.isEmpty {
                    Section(String(localized: "player.settings.audio")) {
                        ForEach(viewModel.availableAudioTracks) { track in
                            trackRow(name: track.displayName, isSelected: viewModel.selectedAudioTrack == track) {
                                viewModel.selectAudioTrack(track)
                            }
                        }
                    }
                }
            }
            #if os(tvOS)
            .listStyle(.plain)
            #else
            .listStyle(.insetGrouped)
            #endif
            .navigationTitle(String(localized: "player.settings.title"))
            #if !os(tvOS)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(String(localized: "player.settings.done")) {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            #endif
        }
        .onAppear {
            rate = viewModel.playbackRate
        }
        .onChange(of: rate) { newRate in
            viewModel.setRate(newRate)
        }
    }

    private func label(for value: Float) -> String {
        switch value {
        case 0.5: return "0.5x"
        case 0.75: return "0.75x"
        case 1.0: return "1x"
        case 1.25: return "1.25x"
        case 1.5: return "1.5x"
        case 2.0: return "2x"
        default: return String(format: "%.2fx", value)
        }
    }

    private func trackRow(name: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(name)
                    .foregroundColor(.primary)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .foregroundColor(.alphaXAccent)
                }
            }
        }
        .buttonStyle(.plain)
    }
}
#endif
