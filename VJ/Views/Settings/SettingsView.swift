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
                    Picker("Appearance", selection: $appState.appearanceMode) {
                        ForEach(AppearanceMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }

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

                    Button {
                        applyAppIcon(for: appState.overlayStyle)
                    } label: {
                        Label("Match App Icon to Theme", systemImage: "app.badge.checkmark")
                    }
                }

                Section("App Icon") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(RetroOverlayStyle.allCases) { style in
                                Button {
                                    appState.overlayStyle = style
                                    applyAppIcon(for: style)
                                } label: {
                                    VStack(spacing: 6) {
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(Color(red: 0.05, green: 0.06, blue: 0.08))
                                            .frame(width: 58, height: 58)
                                            .overlay {
                                                Text("vj")
                                                    .font(.system(size: 24, weight: .bold, design: .monospaced))
                                                    .foregroundStyle(GlassPalette.color(for: style))
                                            }
                                            .overlay(alignment: .topTrailing) {
                                                Circle()
                                                    .fill(GlassPalette.recRed)
                                                    .frame(width: 7, height: 7)
                                                    .padding(8)
                                            }
                                            .overlay {
                                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                    .strokeBorder(
                                                        appState.overlayStyle == style ? GlassPalette.color(for: style) : .white.opacity(0.15),
                                                        lineWidth: appState.overlayStyle == style ? 2 : 0.75
                                                    )
                                            }
                                        Text(style.label.components(separatedBy: " ").last ?? style.label)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("Offline Library & Cache") {
                    Picker("Video Cache Limit", selection: $appState.cacheLimit) {
                        ForEach(CacheLimitOption.allCases) { opt in
                            Text(opt.label).tag(opt)
                        }
                    }
                    LabeledContent(
                        "Local Video Cache",
                        value: ByteCountFormatter.string(
                            fromByteCount: Int64(appState.localLibrary.localVideoStorageBytes()),
                            countStyle: .file
                        )
                    )
                    LabeledContent(
                        "Pending Sync",
                        value: "\(appState.localLibrary.pendingSyncCount) items"
                    )
                    Button {
                        Task { await appState.refreshAll() }
                    } label: {
                        Label("Sync Library Now", systemImage: "arrow.triangle.2.circlepath")
                    }
                    Button(role: .destructive) {
                        appState.localLibrary.clearSyncedVideoCache()
                    } label: {
                        Label("Clear Synced Video Cache", systemImage: "trash")
                    }
                }

                Section("Widgets") {
                    LabeledContent("App Group", value: VJAppGroup.id)
                    LabeledContent("Shared Container", value: VJAppGroup.isSharedContainerAvailable ? "Active" : "Unavailable")
                    if !VJAppGroup.provisionedGroups.isEmpty {
                        LabeledContent("Profile Groups", value: VJAppGroup.provisionedGroups.joined(separator: ", "))
                    }
                    Button {
                        appState.syncWidgetSnapshot()
                    } label: {
                        Label("Sync Widgets Now", systemImage: "arrow.triangle.2.circlepath")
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

    private func applyAppIcon(for style: RetroOverlayStyle) {
        guard UIApplication.shared.supportsAlternateIcons else { return }
        let targetName = style.alternateIconName
        guard UIApplication.shared.alternateIconName != targetName else { return }
        UIApplication.shared.setAlternateIconName(targetName) { error in
            if let error {
                print("Failed to set alternate icon: \(error.localizedDescription)")
            }
        }
    }
}
