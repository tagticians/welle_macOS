import Foundation

public typealias ServiceID = UInt32
public typealias EnsembleID = UInt16

public struct Service: Identifiable, Hashable, Sendable, Codable {
    public let id: ServiceID
    public var label: String
    public var ensembleID: EnsembleID
    public var ensembleLabel: String
    public var channel: String          // e.g. "5B"
    public var audioType: AudioType
    public var programmeType: Int16
    public var language: Int16

    public init(id: ServiceID, label: String, ensembleID: EnsembleID,
                ensembleLabel: String, channel: String, audioType: AudioType,
                programmeType: Int16 = 0, language: Int16 = 0) {
        self.id = id
        self.label = label
        self.ensembleID = ensembleID
        self.ensembleLabel = ensembleLabel
        self.channel = channel
        self.audioType = audioType
        self.programmeType = programmeType
        self.language = language
    }
}

public enum AudioType: Sendable, Codable {
    case dab        // MP2
    case dabPlus    // AAC
    case unknown
}

public struct Ensemble: Identifiable, Hashable, Sendable, Codable {
    public let id: EnsembleID
    public var label: String
    public var channel: String
    public var firstSeen: Date
}

public enum ConnectionState: Sendable, Equatable {
    case disconnected
    case connecting
    case connected
    case error(String)

    public var isConnected: Bool  { if case .connected  = self { return true } else { return false } }
    public var isConnecting: Bool { if case .connecting = self { return true } else { return false } }
    public var isError: Bool      { if case .error      = self { return true } else { return false } }
    public var errorMessage: String? {
        if case .error(let m) = self { return m } else { return nil }
    }
}

public enum SignalQuality: Int, Sendable, CaseIterable {
    case none      = 0
    case poor      = 1
    case fair      = 2
    case good      = 3
    case excellent = 4

    /// Map raw SNR in dB to a 0–4 bar level. Thresholds tuned to typical DAB.
    public static func fromSNR(_ snr: Float) -> SignalQuality {
        switch snr {
        case ..<5:   return .none
        case ..<10:  return .poor
        case ..<15:  return .fair
        case ..<20:  return .good
        default:     return .excellent
        }
    }
}

public enum ScanState: Sendable, Equatable {
    case idle
    case running(channel: String, foundServices: Int)
    case done(finishedAt: Date, foundServices: Int)
}

public struct DABDateTime: Sendable, Equatable {
    public let year, month, day, hour, minute, second: Int
}

public struct Diagnostics: Sendable {
    public var snrDB: Float = 0
    public var inSync: Bool = false
    public var signalPresent: Bool = false
    public var frameErrors: Int = 0
    public var aacErrors: Int = 0
}

public struct MOTSlide: Sendable {
    public enum Format: Sendable { case jpeg, png }
    public let data: Data
    public let format: Format
}

public enum RadioError: Error, Sendable {
    case noInput
    case createFailed
    case startFailed
    case serviceNotFound(ServiceID)
    case unknownChannel(String)
}
