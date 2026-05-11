import SwiftUI
import WelleRadio

struct MiniPlayerView: View {
    @Environment(RadioState.self) private var state
    @Environment(RadioCore.self)  private var core
    @State private var showingPlayer = false

    var body: some View {
        HStack(spacing: 12) {
            thumbnail
            VStack(alignment: .leading, spacing: 2) {
                Text(stationTitle)
                    .font(.subheadline.bold())
                    .lineLimit(1)
                if !state.dynamicLabel.isEmpty {
                    Text(state.dynamicLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            Button {
                core.stopPlayback()
            } label: {
                Image(systemName: "stop.circle.fill")
                    .font(.title2)
                    .symbolRenderingMode(.hierarchical)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Stop")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .onTapGesture { showingPlayer = true }
        .sheet(isPresented: $showingPlayer) {
            NavigationStack { NowPlayingView() }
        }
    }

    private var stationTitle: String {
        guard let s = state.currentService else { return "—" }
        return s.label.isEmpty
            ? String(format: "Service 0x%04X", s.id & 0xFFFF)
            : s.label
    }

    private var thumbnail: some View {
        Group {
            if let art = state.slideArt, let img = PlatformImage.from(art.data) {
                Image(platformImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.secondary.opacity(0.15))
            }
        }
        .frame(width: 40, height: 40)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}
