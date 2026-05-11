import SwiftUI
import WelleRadio

@main
struct WelleAppApp: App {
    @State private var state = RadioState()
    @State private var settings = AppSettings()
    @State private var core: RadioCore!
    private let audio = AudioPlayer()

    init() {
        // RadioCore needs a non-nil state at init; bind after init to keep
        // the @State wrapper happy.
        let s = RadioState()
        let a = AudioPlayer()
        _state = State(initialValue: s)
        _core  = State(initialValue: RadioCore(state: s, audio: a))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(state)
                .environment(settings)
                .environment(core)
                .task {
                    // iOS background audio: needs Background Modes → Audio enabled
                    // in the Xcode target capabilities.
                    #if os(iOS)
                    configureAudioSessioniOS()
                    #endif

                    // Auto-reconnect on launch if we already know how to reach
                    // the receiver. Stays a no-op when the user hasn't set up
                    // a host yet.
                    if !settings.rtlTCPHost.isEmpty && state.connection == .disconnected {
                        do {
                            try core.configure(rtlTCPHost: settings.rtlTCPHost, port: settings.rtlTCPPort)
                            // Park on whichever channel has the most discovered
                            // services — that's the strongest ensemble and most
                            // likely to lock cleanly.
                            let counts = Dictionary(grouping: state.services, by: \.channel)
                                .mapValues(\.count)
                            let channel = counts.max(by: { $0.value < $1.value })?.key ?? "5B"
                            try core.setChannel(channel)
                            try core.start()
                        } catch {
                            state.connection = .error(String(describing: error))
                        }
                    }
                }
        }
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        #endif
    }

    #if os(iOS)
    private func configureAudioSessioniOS() {
        // Lazy import to keep macOS builds clean.
        // import AVFoundation
        // try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        // try? AVAudioSession.sharedInstance().setActive(true)
    }
    #endif
}
