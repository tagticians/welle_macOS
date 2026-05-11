import Foundation
import WelleCore

print("=== WelleSwift spike ===")
print(String(cString: welle_version()))
print("DAB channels supported: \(welle_dab_channel_count())")
print("")
print("Selected channel frequencies:")
for ch in ["5A", "7D", "11A", "12B", "12D"] {
    let hz = welle_dab_channel_frequency_hz(ch)
    let mhz = Double(hz) / 1_000_000
    print("  \(ch): \(String(format: "%.3f", mhz)) MHz")
}

// Receiver lifecycle smoke test (no live rtl_tcp server required).
print("")
print("Receiver smoke test:")
guard let recv = welle_receiver_create() else {
    fatalError("welle_receiver_create returned nil")
}
defer { welle_receiver_destroy(recv) }

let ok = welle_receiver_set_input_rtl_tcp(recv, "127.0.0.1", 1234)
print("  set_input_rtl_tcp(127.0.0.1:1234): \(ok)")

let f = welle_receiver_set_channel(recv, "5B")
print("  set_channel(5B): \(f) Hz")
print("  service_count (before start): \(welle_receiver_service_count(recv))")
print("  done")
