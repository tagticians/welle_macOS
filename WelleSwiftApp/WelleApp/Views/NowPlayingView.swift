import SwiftUI
import WelleRadio

struct NowPlayingView: View {
    @Environment(RadioState.self) private var state
    @Environment(RadioCore.self)  private var core
    @Environment(\.dismiss)       private var dismiss

    var body: some View {
        VStack(spacing: 20) {
            artwork
                .frame(maxWidth: 320)

            VStack(spacing: 8) {
                Text(stationTitle)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                Text(state.dynamicLabel.isEmpty ? " " : state.dynamicLabel)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .frame(minHeight: 44)
            }

            Button {
                core.stopPlayback()
                dismiss()
            } label: {
                Image(systemName: "stop.circle.fill")
                    .font(.system(size: 56))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.primary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Stop")

            HStack(spacing: 8) {
                SignalBars(level: state.signal)
                if let ch = state.currentService?.channel, !ch.isEmpty {
                    Text(ch)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(24)
        .frame(minWidth: 400)
        .fixedSize(horizontal: false, vertical: true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") { dismiss() }
            }
        }
    }

    private var stationTitle: String {
        guard let s = state.currentService else { return "—" }
        return s.label.isEmpty
            ? String(format: "Service 0x%04X", s.id & 0xFFFF)
            : s.label
    }

    private var artwork: some View {
        Group {
            if let art = state.slideArt, let img = PlatformImage.from(art.data) {
                Image(platformImage: img)
                    .resizable()
                    .aspectRatio(1, contentMode: .fit)
            } else {
                RoundedRectangle(cornerRadius: 18)
                    .fill(Color.secondary.opacity(0.12))
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .font(.system(size: 64, weight: .light))
                            .foregroundStyle(.tertiary)
                    }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }
}
