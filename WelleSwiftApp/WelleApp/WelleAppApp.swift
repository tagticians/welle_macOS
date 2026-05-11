import SwiftUI
import WelleRadio
#if os(iOS)
import AVFoundation
#endif

@main
struct WelleAppApp: App {
    @State private var state = RadioState()
    @State private var settings = AppSettings()
    @State private var core: RadioCore!
    private let audio = AudioPlayer()

    init() {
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
                    #if os(iOS)
                    configureAudioSessioniOS()
                    #endif

                    // Auto-connect on launch (background-isolated to avoid
                    // blocking the SwiftUI lifecycle on iOS's watchdog).
                    if !settings.rtlTCPHost.isEmpty && state.connection == .disconnected {
                        let host = settings.rtlTCPHost
                        let port = settings.rtlTCPPort
                        let parkChannel = Dictionary(grouping: state.services, by: \.channel)
                            .mapValues(\.count)
                            .max(by: { $0.value < $1.value })?.key ?? "5B"
                        connectAsync(host: host, port: port, channel: parkChannel)
                    }
                }
        }
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        #endif
    }

    private func connectAsync(host: String, port: Int, channel: String) {
        let coreRef = core!
        let stateRef = state
        Task.detached(priority: .userInitiated) {
            do {
                try coreRef.configure(rtlTCPHost: host, port: port)
                try coreRef.setChannel(channel)
                try coreRef.start()
            } catch {
                await MainActor.run {
                    stateRef.connection = .error(String(describing: error))
                }
            }
        }
    }

    #if os(iOS)
    private func configureAudioSessioniOS() {
        // Required before AVAudioEngine can play audio on iOS. Without this,
        // AVAudioEngine.start() throws and audio is silent.
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true, options: [])
    }
    #endif
}
