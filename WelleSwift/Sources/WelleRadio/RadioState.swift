import Foundation
import Observation

/// Observable model that backs the SwiftUI views.
///
/// All mutations happen on the main actor. The `RadioCore` bridge schedules
/// updates here via `DispatchQueue.main.async`; from C callbacks on welle.io
/// worker threads.
///
/// Services, ensembles, and favorites are persisted to UserDefaults so a
/// scan survives a quit. Saves are debounced (~1 s) to avoid hammering disk
/// during a heavy scan.
@MainActor
@Observable
public final class RadioState {
    public var connection: ConnectionState = .disconnected
    public var services: [Service] = []                { didSet { schedulePersist() } }
    public var ensembles: [Ensemble] = []              { didSet { schedulePersist() } }
    public var favorites: Set<ServiceID> = []          { didSet { schedulePersist() } }

    public var currentService: Service?
    public var dynamicLabel: String = ""
    public var slideArt: MOTSlide?

    public var signal: SignalQuality = .none
    public var diagnostics = Diagnostics()
    public var lastDateTime: DABDateTime?
    public var scan: ScanState = .idle

    public init() {
        loadPersistedState()
    }

    // MARK: – Favorites

    public func toggleFavorite(_ id: ServiceID) {
        if favorites.contains(id) { favorites.remove(id) }
        else { favorites.insert(id) }
    }

    public func isFavorite(_ id: ServiceID) -> Bool {
        favorites.contains(id)
    }

    // MARK: – Service index

    public func service(id: ServiceID) -> Service? {
        services.first(where: { $0.id == id })
    }

    public func ensemble(forChannel channel: String) -> Ensemble? {
        ensembles.first(where: { $0.channel == channel })
    }

    public var sortedAll: [Service] {
        services.sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
    }

    public var favoriteServices: [Service] {
        sortedAll.filter { favorites.contains($0.id) }
    }

    public var nonFavoriteServices: [Service] {
        sortedAll.filter { !favorites.contains($0.id) }
    }

    // MARK: – Persistence

    // v1 keys held data corrupted by a now-fixed merge bug that rebranded
    // every service with the last-scanned channel. Bumping the version
    // forces a clean re-scan with correct per-service channel tagging.
    private static let servicesKey  = "welle.services.v2"
    private static let ensemblesKey = "welle.ensembles.v2"
    private static let favoritesKey = "welle.favorites.v2"
    private var saveTask: Task<Void, Never>?
    private var loading = true

    private func loadPersistedState() {
        let d = UserDefaults.standard
        if let data = d.data(forKey: Self.servicesKey),
           let v = try? JSONDecoder().decode([Service].self, from: data) {
            // One-time cleanup: clear hex-fallback labels that the previous
            // bridge baked in (e.g. "0x8201"). They were placeholders, never
            // real station names. Empty string lets the UI show a styled
            // "Station" placeholder until the real label decodes.
            services = v.map { svc in
                var s = svc
                if Self.looksLikeHexFallback(s.label) { s.label = "" }
                return s
            }
        }
        if let data = d.data(forKey: Self.ensemblesKey),
           let v = try? JSONDecoder().decode([Ensemble].self, from: data) {
            // Same cleanup for ensemble labels that the previous code stored
            // as "Ensemble 32841" before we switched to leaving them empty
            // until welle.io decodes the real one.
            ensembles = v.map { e in
                var c = e
                if c.label.hasPrefix("Ensemble ") { c.label = "" }
                return c
            }
        }
        if let data = d.data(forKey: Self.favoritesKey),
           let v = try? JSONDecoder().decode(Set<ServiceID>.self, from: data) {
            favorites = v
        }
        loading = false
    }

    private static func looksLikeHexFallback(_ s: String) -> Bool {
        guard s.hasPrefix("0x"), s.count == 6 else { return false }
        return s.dropFirst(2).allSatisfy { $0.isHexDigit }
    }

    private func schedulePersist() {
        if loading { return }
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, !Task.isCancelled else { return }
            self.persistNow()
        }
    }

    private func persistNow() {
        let d = UserDefaults.standard
        if let data = try? JSONEncoder().encode(services)  { d.set(data, forKey: Self.servicesKey) }
        if let data = try? JSONEncoder().encode(ensembles) { d.set(data, forKey: Self.ensemblesKey) }
        if let data = try? JSONEncoder().encode(favorites) { d.set(data, forKey: Self.favoritesKey) }
    }
}
