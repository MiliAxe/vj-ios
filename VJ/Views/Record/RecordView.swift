import PhotosUI
import SwiftUI

struct RecordView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var recorder = CameraRecorder()

    @State private var showUploadSheet = false
    @State private var showQueueSheet = false
    @State private var pendingURL: URL?
    @State private var clipTitle = ""
    @State private var clipTags = ""
    @State private var clipNote = ""
    @State private var selectedProfile = "terry"
    @State private var pickedItem: PhotosPickerItem?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if recorder.permissionDenied {
                ContentUnavailableView(
                    "Camera Access Needed",
                    systemImage: "camera.fill",
                    description: Text("Allow camera and microphone access in iOS Settings to record entries.")
                )
            } else {
                CameraPreviewLayerView(
                    session: recorder.session,
                    videoAngle: recorder.currentVideoAngle,
                    isFrontCamera: recorder.usingFrontCamera
                )
                .ignoresSafeArea()
            }

            if appState.retroOverlayEnabled {
                RetroOSDOverlay(
                    style: appState.overlayStyle,
                    isRecording: recorder.isRecording,
                    elapsedSeconds: recorder.elapsedSeconds,
                    profileName: selectedProfile,
                    audioLevel: recorder.audioLevel
                )
                .padding(.top, 56)
                .padding(.bottom, 130)
            }

            VStack {
                topBar
                if appState.isCompressing {
                    HStack(spacing: 8) {
                        ProgressView().tint(.white)
                        Text("Compressing HEVC…")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .liquidGlassCapsule(tint: GlassPalette.vhsYellow)
                }
                Spacer()
                bottomControls
            }
            .padding()
        }
        .onAppear {
            selectedProfile = appState.defaultProfile
            recorder.prepare()
        }
        .onDisappear {
            recorder.stopSession()
        }
        .onChange(of: recorder.lastRecordedURL) { _, url in
            guard let url else { return }
            pendingURL = url
            clipTitle = ""
            clipTags = ""
            clipNote = ""
            showUploadSheet = true
        }
        .onChange(of: pickedItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                        .appendingPathComponent("vj_pending", isDirectory: true)
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    let url = dir.appendingPathComponent("import_\(Int(Date().timeIntervalSince1970)).mov")
                    try? data.write(to: url)
                    pendingURL = url
                    showUploadSheet = true
                }
            }
        }
        .sheet(isPresented: $showUploadSheet) {
            uploadComposerSheet
        }
        .sheet(isPresented: $showQueueSheet) {
            UploadQueueSheet(uploadQueue: appState.uploadQueue, client: appState.apiClient)
        }
    }

    private var topBar: some View {
        HStack {
            Menu {
                ForEach(availableProfileNames, id: \.self) { name in
                    Button(name) { selectedProfile = name }
                }
            } label: {
                Label(selectedProfile, systemImage: "film")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
            .liquidGlassCapsule()

            Spacer()

            Button {
                recorder.toggleLandscapeLock()
            } label: {
                Label(
                    recorder.landscapeLocked ? "16:9" : "Auto",
                    systemImage: recorder.landscapeLocked ? "rectangle.fill" : "rotate.right"
                )
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .liquidGlassCapsule(tint: recorder.landscapeLocked ? GlassPalette.cyanDeck : nil)
            .disabled(recorder.isRecording)

            Button {
                appState.retroOverlayEnabled.toggle()
            } label: {
                Label("OSD", systemImage: appState.retroOverlayEnabled ? "viewfinder.circle.fill" : "viewfinder.circle")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
            .liquidGlassCapsule(tint: appState.retroOverlayEnabled ? GlassPalette.vhsYellow : nil)

            Button {
                showQueueSheet = true
            } label: {
                let count = appState.uploadQueue.items.filter { $0.status != .completed }.count
                Label("\(count)", systemImage: "arrow.up.circle")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
            .liquidGlassCapsule()
        }
        .foregroundStyle(.white)
    }

    private var bottomControls: some View {
        HStack(spacing: 32) {
            PhotosPicker(selection: $pickedItem, matching: .videos) {
                Image(systemName: "photo.on.rectangle")
                    .font(.title3)
                    .frame(width: 52, height: 52)
            }
            .liquidGlassCapsule()

            Button {
                recorder.toggleRecording()
            } label: {
                ZStack {
                    Circle()
                        .strokeBorder(.white, lineWidth: 4)
                        .frame(width: 78, height: 78)
                    if recorder.isRecording {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(GlassPalette.recRed)
                            .frame(width: 30, height: 30)
                    } else {
                        Circle()
                            .fill(GlassPalette.recRed)
                            .frame(width: 62, height: 62)
                    }
                }
            }

            Button {
                recorder.flipCamera()
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .font(.title3)
                    .frame(width: 52, height: 52)
            }
            .liquidGlassCapsule()
            .disabled(recorder.isRecording)
        }
        .foregroundStyle(.white)
        .padding(.bottom, 16)
    }

    private var availableProfileNames: [String] {
        let fromServer = appState.profiles.map(\.name)
        return fromServer.isEmpty ? ["potato", "compact", "terry", "balanced", "hq"] : fromServer
    }

    private var uploadComposerSheet: some View {
        NavigationStack {
            Form {
                Section("Entry Metadata") {
                    TextField("Title (optional)", text: $clipTitle)
                    TextField("Tags (comma-separated)", text: $clipTags)
                    Picker("Target Profile", selection: $selectedProfile) {
                        ForEach(availableProfileNames, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                }
                Section("Quick Note") {
                    TextEditor(text: $clipNote)
                        .frame(minHeight: 110)
                }
            }
            .navigationTitle("Save Entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Discard") {
                        if let url = pendingURL {
                            try? FileManager.default.removeItem(at: url)
                        }
                        pendingURL = nil
                        showUploadSheet = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(appState.isConnected ? "Save & Sync" : "Save Offline") {
                        if let url = pendingURL {
                            let t = clipTitle
                            let tg = clipTags
                            let prof = selectedProfile
                            let nt = clipNote
                            Task {
                                await appState.saveRecordedClipLocally(
                                    rawURL: url,
                                    title: t,
                                    tags: tg,
                                    profile: prof,
                                    note: nt
                                )
                            }
                        }
                        pendingURL = nil
                        showUploadSheet = false
                    }
                    .bold()
                }
            }
        }
    }
}

private struct UploadQueueSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var uploadQueue: UploadQueue
    let client: VJAPIClient

    var body: some View {
        NavigationStack {
            List {
                if uploadQueue.items.isEmpty {
                    ContentUnavailableView("Queue Empty", systemImage: "checkmark.circle")
                } else {
                    ForEach(uploadQueue.items) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title.isEmpty ? item.filename : item.title)
                                    .font(.headline)
                                Text("\(item.profile) • \(ByteCountFormatter.string(fromByteCount: item.sizeBytes, countStyle: .file))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if let err = item.errorMessage {
                                    Text(err)
                                        .font(.caption2)
                                        .foregroundStyle(.red)
                                }
                            }
                            Spacer()
                            switch item.status {
                            case .queued:
                                Image(systemName: "clock").foregroundStyle(.secondary)
                            case .uploading:
                                ProgressView()
                            case .completed:
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(GlassPalette.phosphorGreen)
                            case .failed:
                                Button("Retry") {
                                    uploadQueue.retry(itemID: item.id, using: client)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                        }
                    }
                    .onDelete { offsets in
                        for idx in offsets {
                            let id = uploadQueue.items[idx].id
                            uploadQueue.remove(itemID: id)
                        }
                    }
                }
            }
            .navigationTitle("Upload Queue")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Clear Done") { uploadQueue.clearCompleted() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
