import SwiftUI
import WelleRadio

struct ScanView: View {
    @Environment(RadioState.self) private var state
    @Environment(RadioCore.self)  private var core
    @Environment(AppSettings.self) private var settings

    var body: some View {
        Form {
            Section {
                primaryButton
                    .frame(maxWidth: .infinity)
            } header: {
                Text("Channel scan")
            } footer: {
                Text("Sweeps the DAB Band III channels 5A through 13F, locking onto each ensemble it finds. Takes about 3–4 minutes for a full sweep.")
                    .font(.footnote)
            }

            switch state.scan {
            case .running(let channel, let found):
                Section("In progress") {
                    HStack {
                        ProgressView()
                            .controlSize(.small)
                            .padding(.trailing, 4)
                        Text("Tuning **\(channel)**")
                    }
                    LabeledContent("Services found", value: "\(found)")
                }
            case .done(let at, let found):
                Section("Last scan") {
                    LabeledContent("Finished", value: at.formatted(.relative(presentation: .named)))
                    LabeledContent("Services found", value: "\(found)")
                }
            case .idle:
                EmptyView()
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Scan")
        .frame(maxWidth: 640)
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder
    private var primaryButton: some View {
        let isScanning: Bool = {
            if case .running = state.scan { return true } else { return false }
        }()
        let label = isScanning ? "Stop scan" : "Start scan"
        let symbol = isScanning ? "stop.fill" : "play.fill"
        let role: ButtonRole? = isScanning ? .destructive : nil

        Button(role: role) {
            if isScanning {
                core.stopScan()
            } else {
                Task {
                    if !state.connection.isConnected {
                        try? core.configure(rtlTCPHost: settings.rtlTCPHost, port: settings.rtlTCPPort)
                        try? core.setChannel("5B")
                        try? core.start()
                    }
                    core.startScan()
                }
            }
        } label: {
            Label(label, systemImage: symbol)
                .frame(maxWidth: 320, minHeight: 28)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }
}
