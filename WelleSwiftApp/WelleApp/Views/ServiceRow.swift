import SwiftUI
import WelleRadio

struct ServiceRow: View {
    @Environment(RadioState.self) private var state
    let service: Service
    let isFavorite: Bool
    let onToggleFavorite: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            leading
                .frame(width: 16)

            VStack(alignment: .leading, spacing: 2) {
                Text(displayName)
                    .font(.body.weight(isPlaying ? .semibold : .regular))
                    .italic(labelMissing)
                    .foregroundStyle(textColor)
                    .lineLimit(1)
                if !rowSubtitle.isEmpty {
                    Text(rowSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            Button(action: onToggleFavorite) {
                Image(systemName: isFavorite ? "star.fill" : "star")
                    .foregroundStyle(isFavorite ? Color.yellow : Color.secondary.opacity(0.4))
                    .font(.callout)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isFavorite ? "Remove favorite" : "Add favorite")

            channelChip
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isPlaying ? channelColor.opacity(0.12) : .clear)
        )
    }

    private var isPlaying: Bool {
        state.currentService?.id == service.id
    }

    @ViewBuilder
    private var leading: some View {
        if isPlaying {
            // Animated waveform in the channel hue: the visual primary signal
            // for "this is the one that's playing".
            Image(systemName: "waveform")
                .font(.callout)
                .symbolEffect(.variableColor.iterative, options: .repeating)
                .foregroundStyle(channelColor)
        } else {
            RoundedRectangle(cornerRadius: 3)
                .fill(channelColor)
                .frame(width: 4, height: 28)
        }
    }

    private var labelMissing: Bool { service.label.isEmpty }

    private var displayName: String {
        labelMissing ? "Station" : service.label
    }

    private var textColor: Color {
        if labelMissing { return .secondary }
        return .primary
    }

    private var rowSubtitle: String {
        let kind = (service.audioType == .dabPlus) ? "DAB+" : "DAB"
        let ensLabel = state.ensemble(forChannel: service.channel)?.label ?? ""
        if !ensLabel.isEmpty {
            return "\(kind) • \(ensLabel)"
        }
        return kind
    }

    private var channelChip: some View {
        Text(service.channel)
            .font(.caption.monospaced())
            .foregroundStyle(channelColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(channelColor.opacity(0.12), in: Capsule())
    }

    private var channelColor: Color { Color.channelTint(service.channel) }
}
