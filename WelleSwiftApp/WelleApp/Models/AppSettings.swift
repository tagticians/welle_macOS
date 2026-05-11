import Foundation
import Observation

/// User-visible app preferences. Backed by UserDefaults.
@Observable
final class AppSettings {
    private let defaults = UserDefaults.standard
    private static let hostKey = "rtl_tcp_host"
    private static let portKey = "rtl_tcp_port"

    var rtlTCPHost: String {
        didSet { defaults.set(rtlTCPHost, forKey: Self.hostKey) }
    }
    var rtlTCPPort: Int {
        didSet { defaults.set(rtlTCPPort, forKey: Self.portKey) }
    }

    init() {
        self.rtlTCPHost = defaults.string(forKey: Self.hostKey) ?? ""
        let savedPort = defaults.integer(forKey: Self.portKey)
        self.rtlTCPPort = savedPort > 0 ? savedPort : 1234
    }
}
