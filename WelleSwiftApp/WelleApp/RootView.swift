import SwiftUI
import WelleRadio

/// Top-level container. Adapts:
///  - iPhone (compact): TabView at the bottom + sheet for Now Playing.
///  - iPad / Mac: 3-column NavigationSplitView. Now Playing is always the
///    right column, like Mail's preview pane or Music's lyrics inspector.
struct RootView: View {
    @Environment(RadioState.self) private var state
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var focusMode: Bool = false

    var body: some View {
        ZStack(alignment: .top) {
            if focusMode {
                // Focus mode: full-window player. NavigationSplitView's
                // columnVisibility doesn't support hiding sidebar+content
                // simultaneously in 3-column mode (Apple only ships
                // .detailOnly for 2-column splits), so we swap the entire
                // layout instead.
                NowPlayingPaneView(focusMode: $focusMode)
                    .transition(.opacity)
            } else {
                mainNavigation
                    .transition(.opacity)
            }

            ConnectionBanner(state: state.connection)
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .allowsHitTesting(false)
        }
        .animation(.snappy, value: focusMode)
        .animation(.snappy, value: state.currentService?.id)
        .animation(.snappy, value: state.connection)
    }

    @ViewBuilder
    private var mainNavigation: some View {
        #if os(macOS)
        sidebarLayout
        #else
        if hSize == .regular {
            sidebarLayout
        } else {
            compactLayout
        }
        #endif
    }

    // MARK: - Compact (iPhone) layout

    #if os(iOS)
    @State private var showingPlayerSheet = false

    private var compactLayout: some View {
        TabView {
            NavigationStack { StationsView() }
                .tabItem { Label("Stations", systemImage: "antenna.radiowaves.left.and.right") }
            NavigationStack { ScanView() }
                .tabItem { Label("Scan", systemImage: "dot.radiowaves.left.and.right") }
            NavigationStack { SettingsView() }
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .overlay(alignment: .bottom) {
            if state.currentService != nil {
                MiniPlayerView()
                    .onTapGesture { showingPlayerSheet = true }
                    .padding(.bottom, 48) // clear the tab bar
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .sheet(isPresented: $showingPlayerSheet) {
            NavigationStack { NowPlayingView() }
        }
    }
    #endif

    // MARK: - Sidebar (Mac / iPad) layout

    @State private var sidebarSelection: SidebarSection? = .stations

    private var sidebarLayout: some View {
        NavigationSplitView {
            List(SidebarSection.allCases, id: \.self, selection: $sidebarSelection) { section in
                Label(section.title, systemImage: section.symbol)
            }
            .navigationTitle("WelleSwift")
            #if os(macOS)
            .listStyle(.sidebar)
            #endif
        } content: {
            switch sidebarSelection ?? .stations {
            case .stations: NavigationStack { StationsView() }
            case .scan:     NavigationStack { ScanView() }
            case .settings: NavigationStack { SettingsView() }
            }
        } detail: {
            NowPlayingPaneView(focusMode: $focusMode)
                .navigationSplitViewColumnWidth(min: 280, ideal: 340, max: 420)
        }
        .navigationSplitViewStyle(.balanced)
    }
}

enum SidebarSection: CaseIterable, Hashable {
    case stations, scan, settings
    var title: String {
        switch self {
        case .stations: return "Stations"
        case .scan:     return "Scan"
        case .settings: return "Settings"
        }
    }
    var symbol: String {
        switch self {
        case .stations: return "antenna.radiowaves.left.and.right"
        case .scan:     return "dot.radiowaves.left.and.right"
        case .settings: return "gearshape"
        }
    }
}

/// Right-column inspector pane on macOS / iPad. Always present in the
/// 3-column NavigationSplitView; shows an empty state when nothing is
/// playing, the full player when a service is current.
struct NowPlayingPaneView: View {
    @Environment(RadioState.self) private var state
    @Environment(RadioCore.self)  private var core
    @Binding var focusMode: Bool

    var body: some View {
        Group {
            if state.currentService != nil {
                playing
            } else {
                idle
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial)
        .overlay(alignment: .topTrailing) {
            focusToggle.padding(12)
        }
    }

    private var focusToggle: some View {
        Button {
            focusMode.toggle()
        } label: {
            Image(systemName: focusMode
                  ? "arrow.down.right.and.arrow.up.left"
                  : "arrow.up.left.and.arrow.down.right")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(6)
                .background(.thinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
        .help(focusMode ? "Show library" : "Hide library")
    }

    private var idle: some View {
        VStack(spacing: 12) {
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.system(size: 56, weight: .ultraLight))
                .foregroundStyle(.tertiary)
            Text("Nothing playing")
                .font(.title3.bold())
                .foregroundStyle(.secondary)
            Text("Pick a station from the list.")
                .font(.callout)
                .foregroundStyle(.tertiary)
        }
        .padding()
    }

    private var playing: some View {
        ZStack {
            // Soft channel-tinted backdrop fills the pane behind the artwork.
            // Gives each station identity without overpowering the foreground.
            if let ch = state.currentService?.channel {
                LinearGradient(
                    colors: [
                        Color.channelTint(ch).opacity(0.28),
                        Color.channelTint(ch).opacity(0.06),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()
            }

            VStack(spacing: 20) {
                Text("NOW PLAYING")
                    .font(.caption2.bold())
                    .tracking(1.4)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 4)

                artwork
                    .frame(maxWidth: 280)

                VStack(spacing: 6) {
                    Text(stationTitle)
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                    if !nowPlayingSubtitle.isEmpty {
                        Text(nowPlayingSubtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Text(state.dynamicLabel.isEmpty ? " " : state.dynamicLabel)
                        .font(.callout)
                        .foregroundStyle(.primary.opacity(0.8))
                        .multilineTextAlignment(.center)
                        .lineLimit(4)
                        .frame(minHeight: 52)
                        .padding(.top, 4)
                }
                .padding(.horizontal)

                stopButton

                HStack(spacing: 8) {
                    SignalBars(level: state.signal)
                    if let svc = state.currentService, !svc.channel.isEmpty {
                        Text(svc.channel)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 4)

                Spacer(minLength: 0)
            }
            .padding(.vertical, 16)
            .padding(.horizontal, 20)
        }
    }

    /// Filled circular stop button — strong visual weight, channel-tinted.
    private var stopButton: some View {
        let tint: Color = state.currentService.map { Color.channelTint($0.channel) } ?? .accentColor
        return Button {
            core.stopPlayback()
        } label: {
            ZStack {
                Circle()
                    .fill(tint)
                    .frame(width: 68, height: 68)
                Image(systemName: "stop.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .shadow(color: tint.opacity(0.35), radius: 12, x: 0, y: 6)
            .shadow(color: .black.opacity(0.12), radius: 3, x: 0, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Stop")
    }

    private var stationTitle: String {
        guard let s = state.currentService else { return "—" }
        return s.label.isEmpty ? "Station" : s.label
    }

    private var nowPlayingSubtitle: String {
        guard let s = state.currentService else { return "" }
        if let ens = state.ensemble(forChannel: s.channel), !ens.label.isEmpty {
            return ens.label
        }
        return s.audioType == .dabPlus ? "DAB+" : "DAB"
    }

    private var artwork: some View {
        Group {
            if let art = state.slideArt, let img = PlatformImage.from(art.data) {
                Image(platformImage: img)
                    .resizable()
                    .aspectRatio(1, contentMode: .fit)
            } else {
                placeholderArtwork
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.25), radius: 20, x: 0, y: 12)
        .shadow(color: .black.opacity(0.12), radius: 4, x: 0, y: 2)
    }

    private var placeholderArtwork: some View {
        let tint: Color = state.currentService.map { Color.channelTint($0.channel) } ?? .gray
        return ZStack {
            LinearGradient(
                colors: [tint.opacity(0.85), tint.opacity(0.4)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.system(size: 88, weight: .ultraLight))
                .foregroundStyle(.white.opacity(0.75))
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// Banner that appears at the top of the window when the radio is connecting,
/// errored, or otherwise needs the user's attention. Hides itself when the
/// connection is happy and silent.
struct ConnectionBanner: View {
    let state: ConnectionState

    var body: some View {
        if let info = bannerInfo {
            HStack(spacing: 10) {
                if state.isConnecting {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: info.icon)
                        .foregroundStyle(info.tint)
                }
                Text(info.text)
                    .font(.subheadline)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(info.tint.opacity(0.3), lineWidth: 0.5)
            )
            .frame(maxWidth: 480)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private var bannerInfo: (icon: String, text: String, tint: Color)? {
        switch state {
        case .disconnected: return nil
        case .connecting:   return ("antenna.radiowaves.left.and.right", "Connecting to receiver…", .yellow)
        case .connected:    return nil
        case .error(let m): return ("exclamationmark.triangle.fill", m, .red)
        }
    }
}
