import Foundation
import Observation
import WelleCore

/// Swift wrapper around `welle_receiver_t`. Owns the C handle, configures
/// callbacks, marshals events to the main actor for `RadioState`, and routes
/// audio samples directly to `AudioPlayer` (no main-actor hop, latency-critical).
///
/// Threading: the C callbacks fire on welle.io's worker threads. Anything
/// touching `RadioState` is dispatched to the main queue. Audio samples are
/// pushed to the player without a hop.
///
/// `@Observable` is applied so SwiftUI can hold it in `.environment(_:)`;
/// no fields are actually observed externally (state lives in `RadioState`).
@Observable
public final class RadioCore: @unchecked Sendable {

    public let state: RadioState                    // MainActor
    public let audio: AudioPlayer                   // Internally thread-safe

    private var handle: OpaquePointer?              // welle_receiver_t*
    private var currentChannel: String = ""
    private var refreshTimer: DispatchSourceTimer?
    private var scanTask: Task<Void, Never>?

    // Serial queue + coalescing flag for refreshServiceList. The C bridge
    // shares a single `label_scratch` std::string across calls; without this,
    // concurrent refreshes from onServiceDetected and the periodic timer race
    // on that buffer and triggers a "pointer being freed was not allocated".
    private let refreshQueue = DispatchQueue(label: "WelleRadio.RadioCore.Refresh", qos: .utility)
    private let refreshLock = NSLock()
    private var refreshPending = false

    public var isScanning: Bool { scanTask != nil }

    /// Walk DAB Band III channels, ~6 s each, letting the receiver lock and
    /// announce services. The receiver must already be `start()`-ed; this
    /// just retunes the input. Cancelable via `stopScan()`.
    public func startScan() {
        scanTask?.cancel()
        let s = state
        let core = self

        scanTask = Task.detached(priority: .userInitiated) {
            let channels = (5...13).flatMap { n in
                ["A", "B", "C", "D"].map { "\(n)\($0)" }
            }
            do {
                // 10 s/channel gives FIB-1 enough cycles to deliver service
                // labels too, not just service IDs. 6 s was missing the longer
                // label cycles on busy ensembles.
                for ch in channels {
                    if Task.isCancelled { break }
                    try core.setChannel(ch)
                    let foundCount = await s.services.count
                    await MainActor.run {
                        s.scan = .running(channel: ch, foundServices: foundCount)
                    }
                    try? await Task.sleep(for: .seconds(10))
                }
                let total = await s.services.count
                let cancelled = Task.isCancelled
                // Park the receiver on a known good channel so it isn't left
                // hunting for sync on whatever empty channel ended the loop.
                let parkChannel = await MainActor.run { s.services.first?.channel } ?? "5B"
                try? core.setChannel(parkChannel)
                await MainActor.run {
                    s.scan = cancelled ? .idle
                                       : .done(finishedAt: Date(), foundServices: total)
                }
            } catch {
                await MainActor.run {
                    s.connection = .error(String(describing: error))
                    s.scan = .idle
                }
            }
        }
    }

    public func stopScan() {
        scanTask?.cancel()
        scanTask = nil
        Task { @MainActor in
            if case .running = state.scan { state.scan = .idle }
        }
    }

    public init(state: RadioState, audio: AudioPlayer) {
        self.state = state
        self.audio = audio
    }

    deinit {
        refreshTimer?.cancel()
        if let h = handle {
            welle_receiver_destroy(h)
        }
    }

    private func startPeriodicRefresh() {
        refreshTimer?.cancel()
        let t = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        t.schedule(deadline: .now() + 1.5, repeating: 1.5)
        t.setEventHandler { [weak self] in self?.refreshServiceList() }
        t.resume()
        refreshTimer = t
    }

    private func stopPeriodicRefresh() {
        refreshTimer?.cancel()
        refreshTimer = nil
    }

    // MARK: - Lifecycle

    /// Connect to an rtl_tcp source. Synchronous setup, no actual TCP yet.
    public func configure(rtlTCPHost host: String, port: Int) throws {
        if handle == nil {
            handle = welle_receiver_create()
            guard handle != nil else { throw RadioError.createFailed }
            installCallbacks()
        }
        let ok = welle_receiver_set_input_rtl_tcp(handle, host, Int32(port))
        guard ok else { throw RadioError.createFailed }
    }

    public func setChannel(_ name: String) throws {
        guard let h = handle else { throw RadioError.noInput }
        let hz = welle_receiver_set_channel(h, name)
        guard hz > 0 else { throw RadioError.unknownChannel(name) }
        currentChannel = name
    }

    /// Start receiving. Updates `state.connection` to `.connecting` then either
    /// `.connected` or `.error` based on welle.io callbacks.
    public func start() throws {
        guard let h = handle else { throw RadioError.noInput }
        Task { @MainActor in state.connection = .connecting }
        guard welle_receiver_start(h) else {
            Task { @MainActor in state.connection = .error("start() returned false") }
            throw RadioError.startFailed
        }
        // rtl_tcp socket is open. From the user's perspective we're connected
        // to the *receiver* — DAB signal lock is a separate matter and may
        // take a few seconds on a marginal channel, but the connection chip
        // shouldn't be stuck spinning while we wait for sync.
        Task { @MainActor in self.markConnectedIfNeeded() }
        startPeriodicRefresh()
    }

    /// Stop only the currently-playing audio service. The receiver keeps
    /// running so the user can tap another station right after.
    public func stopPlayback() {
        guard let h = handle else { return }
        welle_receiver_stop_playback(h)
        Task { @MainActor in
            state.currentService = nil
            state.dynamicLabel = ""
            state.slideArt = nil
        }
    }

    /// Full disconnect: stops the receiver and frees the rtl_tcp connection.
    /// Used only from Settings → Disconnect.
    public func stop() {
        guard let h = handle else { return }
        stopPeriodicRefresh()
        stopScan()
        welle_receiver_stop(h)
        Task { @MainActor in
            state.connection = .disconnected
            state.currentService = nil
            state.dynamicLabel = ""
            state.slideArt = nil
        }
    }

    /// Start playing a service. If the service was discovered on a different
    /// DAB channel than what the receiver is currently tuned to, retune first
    /// and retry until the receiver re-locks and welle.io recognises the
    /// service ID.
    public func playService(_ id: ServiceID) {
        guard let h = handle else { return }

        Task { @MainActor [weak self] in
            guard let self else { return }
            guard let svc = self.state.service(id: id) else { return }

            let needsRetune = !svc.channel.isEmpty && svc.channel != self.currentChannel

            // Show the player immediately with a "Tuning…" subtitle if we're
            // going to retune; otherwise blank.
            self.state.currentService = svc
            self.state.dynamicLabel = needsRetune ? "Tuning to \(svc.channel)…" : ""
            self.state.slideArt = nil

            if needsRetune {
                // Full receiver rebuild on the new frequency. This is what
                // welle.io expects for ensemble switching; a lighter
                // restart_decoder leaves OFDM frequency correction in a stale
                // state and the lock is never reliable.
                let hz = welle_receiver_force_retune(h, svc.channel)
                if hz > 0 { self.currentChannel = svc.channel }
                // Full receiver restart: OFDM thread needs ~2 s to come back,
                // plus ~3 s for sync + FIC. Give it 5 s before first attempt.
                try? await Task.sleep(for: .seconds(5))
            }

            // Retry play until the FIC catches up or we give up.
            let attempts = needsRetune ? 15 : 3
            for _ in 0..<attempts {
                if Task.isCancelled { return }
                if welle_receiver_play_service(h, id) {
                    self.state.dynamicLabel = ""
                    return
                }
                try? await Task.sleep(for: .seconds(1))
            }

            self.state.dynamicLabel = "Could not tune to this station."
        }
    }

    /// Queue a service-list refresh. Multiple calls collapse into one in-flight
    /// refresh; further calls during execution are dropped (the next periodic
    /// fire will pick up the latest state). All calls run serially on a
    /// dedicated queue so the C bridge's `label_scratch` is never raced on.
    public func refreshServiceList() {
        refreshLock.lock()
        let already = refreshPending
        refreshPending = true
        refreshLock.unlock()
        if already { return }

        refreshQueue.async { [weak self] in
            guard let self else { return }
            self.refreshLock.lock()
            self.refreshPending = false
            self.refreshLock.unlock()
            self.performRefresh()
        }
    }

    private func performRefresh() {
        guard let h = handle else { return }
        let count = Int(welle_receiver_service_count(h))
        var infos: [Service] = []
        infos.reserveCapacity(count)
        var info = welle_service_info_t()
        for i in 0..<count {
            if welle_receiver_get_service_at(h, Int32(i), &info) {
                infos.append(makeService(from: info))
            }
        }
        let snapshot = infos
        Task { @MainActor in
            if !snapshot.isEmpty { self.markConnectedIfNeeded() }
            self.state.services = self.merge(existing: self.state.services, with: snapshot)
        }
    }

    @MainActor
    private func markConnectedIfNeeded() {
        if !state.connection.isConnected && !state.connection.isError {
            state.connection = .connected
        }
    }

    // MARK: - Callback marshaling

    private func installCallbacks() {
        guard let h = handle else { return }
        let ud = Unmanaged.passUnretained(self).toOpaque()
        var cb = welle_callbacks_t()
        cb.user_data = ud

        cb.on_snr               = { ud, snr in RadioCore.fromUD(ud)?.onSNR(snr) }
        cb.on_sync_change       = { ud, s   in RadioCore.fromUD(ud)?.onSync(s) }
        cb.on_signal_presence   = { ud, p   in RadioCore.fromUD(ud)?.onSignalPresence(p) }
        cb.on_input_failure     = { ud      in RadioCore.fromUD(ud)?.onInputFailure() }
        cb.on_message           = { ud, lvl, t, t2 in
            RadioCore.fromUD(ud)?.onMessage(level: lvl,
                                       text:  t.map { String(cString: $0) } ?? "",
                                       text2: t2.map { String(cString: $0) } ?? "")
        }
        cb.on_ensemble_detected = { ud, eId in RadioCore.fromUD(ud)?.onEnsembleDetected(eId) }
        cb.on_ensemble_label    = { ud, eId, label in
            RadioCore.fromUD(ud)?.onEnsembleLabel(eId, label.map { String(cString: $0) } ?? "")
        }
        cb.on_service_detected  = { ud, sId in RadioCore.fromUD(ud)?.onServiceDetected(sId) }
        cb.on_date_time         = { ud, y, m, d, hh, mm, ss in
            RadioCore.fromUD(ud)?.onDateTime(year: Int(y), month: Int(m), day: Int(d),
                                        hour: Int(hh), minute: Int(mm), second: Int(ss))
        }
        cb.on_audio             = { ud, samples, count, sr, stereo in
            RadioCore.fromUD(ud)?.onAudio(samples: samples, count: Int(count),
                                     sampleRate: Int(sr), stereo: stereo)
        }
        cb.on_dynamic_label     = { ud, label in
            RadioCore.fromUD(ud)?.onDynamicLabel(label.map { String(cString: $0) } ?? "")
        }
        cb.on_mot_slide         = { ud, data, size, type in
            RadioCore.fromUD(ud)?.onMOTSlide(bytes: data, size: Int(size), type: type)
        }
        cb.on_frame_errors      = { ud, n in RadioCore.fromUD(ud)?.onFrameErrors(Int(n)) }
        cb.on_aac_errors        = { ud, n in RadioCore.fromUD(ud)?.onAACErrors(Int(n)) }

        welle_receiver_set_callbacks(h, &cb)
    }

    private static func fromUD(_ ud: UnsafeMutableRawPointer?) -> RadioCore? {
        guard let p = ud else { return nil }
        return Unmanaged<RadioCore>.fromOpaque(p).takeUnretainedValue()
    }

    // MARK: - Callback implementations (off main actor)

    private func onSNR(_ snr: Float) {
        let q = SignalQuality.fromSNR(snr)
        Task { @MainActor in
            self.state.diagnostics.snrDB = snr
            self.state.signal = q
            if snr > 0 { self.markConnectedIfNeeded() }
        }
    }
    private func onSync(_ s: Bool) {
        Task { @MainActor in
            self.state.diagnostics.inSync = s
            if s { self.markConnectedIfNeeded() }
        }
    }
    private func onSignalPresence(_ p: Bool) {
        Task { @MainActor in
            self.state.diagnostics.signalPresent = p
            if p { self.markConnectedIfNeeded() }
        }
    }
    private func onInputFailure() {
        Task { @MainActor in self.state.connection = .error("input failure") }
    }
    private func onMessage(level: welle_msg_level_t, text: String, text2: String) {
        if level == WELLE_MSG_ERROR {
            Task { @MainActor in self.state.connection = .error("\(text) \(text2)".trimmingCharacters(in: .whitespaces)) }
        }
    }
    private func onEnsembleDetected(_ eId: UInt16) {
        let ch = currentChannel
        Task { @MainActor in
            if !self.state.ensembles.contains(where: { $0.id == eId }) {
                // Start with an empty label; onEnsembleLabel will fill it in.
                // Avoid "Ensemble 32841" as a fallback — it makes the UI look
                // like a debug build.
                self.state.ensembles.append(.init(id: eId, label: "", channel: ch, firstSeen: Date()))
            }
        }
    }
    private func onEnsembleLabel(_ eId: UInt16, _ label: String) {
        Task { @MainActor in
            if let i = self.state.ensembles.firstIndex(where: { $0.id == eId }) {
                self.state.ensembles[i].label = label
            }
            // Don't propagate ensembleLabel to services here — we don't yet
            // track which ensemble each service came from. With multiple
            // channels scanned, propagation would overwrite earlier ensembles'
            // labels with the most recent one across every row.
        }
    }
    private func onServiceDetected(_ sId: UInt32) {
        // Don't call welle.io's API from inside a welle.io callback — the
        // worker thread holds internal locks, and calling getServiceList()
        // here causes a 3-way deadlock with OFDMProcessor::stop().
        // Defer the refresh onto a queue that isn't already holding locks.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.refreshServiceList()
        }
    }
    private func onDateTime(year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int) {
        let dt = DABDateTime(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        Task { @MainActor in self.state.lastDateTime = dt }
    }
    private func onAudio(samples: UnsafePointer<Int16>?, count: Int, sampleRate: Int, stereo: Bool) {
        guard let s = samples, count > 0 else { return }
        audio.enqueue(samples: s, count: count, sampleRate: sampleRate, stereo: stereo)
    }
    private func onDynamicLabel(_ label: String) {
        Task { @MainActor in self.state.dynamicLabel = label }
    }
    private func onMOTSlide(bytes: UnsafePointer<UInt8>?, size: Int, type: welle_mot_type_t) {
        guard let b = bytes, size > 0 else { return }
        let data = Data(bytes: b, count: size)
        let fmt: MOTSlide.Format = (type == WELLE_MOT_PNG) ? .png : .jpeg
        Task { @MainActor in self.state.slideArt = MOTSlide(data: data, format: fmt) }
    }
    private func onFrameErrors(_ n: Int) {
        Task { @MainActor in self.state.diagnostics.frameErrors = n }
    }
    private func onAACErrors(_ n: Int) {
        Task { @MainActor in self.state.diagnostics.aacErrors = n }
    }

    // MARK: - Helpers

    private func makeService(from info: welle_service_info_t) -> Service {
        let label = info.label.map { String(cString: $0) } ?? "Service \(info.service_id)"
        let audioType: AudioType
        switch info.audio_type {
        case WELLE_AUDIO_DAB:     audioType = .dab
        case WELLE_AUDIO_DABPLUS: audioType = .dabPlus
        default:                  audioType = .unknown
        }
        return Service(id: info.service_id, label: label, ensembleID: 0,
                       ensembleLabel: "", channel: currentChannel,
                       audioType: audioType,
                       programmeType: info.programme_type,
                       language: info.language)
    }

    private func merge(existing: [Service], with fresh: [Service]) -> [Service] {
        var byID = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })
        for s in fresh {
            if var e = byID[s.id] {
                // Update mutable fields that arrive after first detection
                // (label fills in via FIG 1/2 a few seconds later).
                if !s.label.isEmpty { e.label = s.label }
                e.audioType = s.audioType
                e.programmeType = s.programmeType
                e.language = s.language
                // DO NOT overwrite channel. It was set at first detection and
                // is authoritative — welle.io's FIC briefly returns
                // cross-channel services during fast retunes, which would
                // mis-tag every service in the list with the last channel
                // scanned.
                byID[s.id] = e
            } else {
                byID[s.id] = s
            }
        }
        return Array(byID.values)
    }
}
