import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var showScanner = false
    @State private var connectionMessage: String?

    private var profileOptions: [String] {
        let remote = appState.profiles.map(\.name)
        return remote.isEmpty ? ["potato", "compact", "terry", "balanced", "hq"] : remote
    }

    var body: some View {
        ZStack {
            VJAmbientBackground()

            Form {
                Section("Server Connection") {
                    TextField("http://192.168.1.10:8080", text: $appState.serverURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)

                    SecureField("API Bearer Token (optional)", text: $appState.apiToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Button {
                        showScanner = true
                    } label: {
                        Label("Scan Pairing QR Code", systemImage: "qrcode.viewfinder")
                    }

                    Button {
                        Task {
                            await appState.refreshAll()
                            connectionMessage = appState.isConnected
                                ? "Connected to vj v\(appState.health?.version ?? "?")"
                                : (appState.lastError ?? "Connection failed")
                        }
                    } label: {
                        Label("Test & Sync", systemImage: "antenna.radiowaves.left.and.right")
                    }

                    if let msg = connectionMessage {
                        Text(msg)
                            .font(.caption)
                            .foregroundStyle(appState.isConnected ? GlassPalette.phosphorGreen : .red)
                    }
                }

                Section("Encryption (Keychain)") {
                    SecureField("GPG Passphrase (optional)", text: $appState.gpgPassphrase)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Text("Stored securely in iOS Keychain and sent via X-VJ-Passphrase header only when unlocking encrypted entries.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Recording & Display") {
                    Picker("Default Profile", selection: $appState.defaultProfile) {
                        ForEach(profileOptions, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }

                    Picker("Calendar", selection: $appState.calendarMode) {
                        ForEach(CalendarDisplayMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }

                    Toggle("Retro Viewfinder OSD", isOn: $appState.retroOverlayEnabled)

                    Picker("OSD Style", selection: $appState.overlayStyle) {
                        ForEach(RetroOverlayStyle.allCases) { style in
                            Text(style.label).tag(style)
                        }
                    }
                }

                Section("About") {
                    LabeledContent("App", value: "vj for iOS & iPadOS")
                    LabeledContent("Version", value: "0.2.0")
                    if let h = appState.health {
                        LabeledContent("Server", value: "v\(h.version)")
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("Settings")
        .sheet(isPresented: $showScanner) {
            NavigationStack {
                QRScannerView { code in
                    if appState.applyPairingPayload(code) {
                        showScanner = false
                    }
                }
                .ignoresSafeArea()
                .navigationTitle("Scan vj QR")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showScanner = false }
                    }
                }
            }
        }
    }
}
