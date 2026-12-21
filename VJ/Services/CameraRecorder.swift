import AVFoundation
import Foundation
import SwiftUI
import UIKit

final class CameraRecorder: NSObject, ObservableObject, @unchecked Sendable {
    @Published var isRunning = false
    @Published var isRecording = false
    @Published var elapsedSeconds: Int = 0
    @Published var usingFrontCamera = true
    @Published var audioLevel: Float = 0.0
    @Published var lastRecordedURL: URL?
    @Published var permissionDenied = false
    @Published var currentVideoAngle: CGFloat = 90
    @Published var landscapeLocked = false

    let session = AVCaptureSession()
    private let movieOutput = AVCaptureMovieFileOutput()
    private let sessionQueue = DispatchQueue(label: "com.miliaxe.vj.camera")
    private var timer: Timer?
    private var orientationObserver: NSObjectProtocol?

    override init() {
        super.init()
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        orientationObserver = NotificationCenter.default.addObserver(
            forName: UIDevice.orientationDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, !self.isRecording, !self.landscapeLocked else { return }
            self.updateRotationFromDevice()
        }
    }

    deinit {
        if let obs = orientationObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    func toggleLandscapeLock() {
        guard !isRecording else { return }
        landscapeLocked.toggle()
        if landscapeLocked {
            currentVideoAngle = usingFrontCamera ? 180 : 0
        } else {
            updateRotationFromDevice()
        }
        applyRotationAngle(currentVideoAngle)
    }

    private func updateRotationFromDevice() {
        let angle: CGFloat
        switch UIDevice.current.orientation {
        case .landscapeLeft:
            // Device rotated CCW (Dynamic Island on left)
            angle = usingFrontCamera ? 180 : 0
        case .landscapeRight:
            // Device rotated CW (Dynamic Island on right)
            angle = usingFrontCamera ? 0 : 180
        case .portraitUpsideDown:
            angle = 270
        case .portrait:
            angle = 90
        default:
            return
        }
        currentVideoAngle = angle
        applyRotationAngle(angle)
    }

    private func applyRotationAngle(_ angle: CGFloat) {
        sessionQueue.async {
            if let connection = self.movieOutput.connection(with: .video),
               connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
        }
    }

    func prepare() {
        let videoStatus = AVCaptureDevice.authorizationStatus(for: .video)
        let audioStatus = AVCaptureDevice.authorizationStatus(for: .audio)

        if videoStatus == .denied || audioStatus == .denied {
            DispatchQueue.main.async { self.permissionDenied = true }
            return
        }

        Task {
            let vOK: Bool
            if videoStatus == .authorized {
                vOK = true
            } else {
                vOK = await AVCaptureDevice.requestAccess(for: .video)
            }
            let aOK: Bool
            if audioStatus == .authorized {
                aOK = true
            } else {
                aOK = await AVCaptureDevice.requestAccess(for: .audio)
            }
            guard vOK && aOK else {
                await MainActor.run { self.permissionDenied = true }
                return
            }
            self.configureSession()
        }
    }

    private func configureSession() {
        sessionQueue.async {
            guard !self.session.isRunning else { return }
            self.session.beginConfiguration()
            self.session.sessionPreset = .hd1280x720

            self.session.inputs.forEach { self.session.removeInput($0) }
            self.session.outputs.forEach { self.session.removeOutput($0) }

            let position: AVCaptureDevice.Position = self.usingFrontCamera ? .front : .back
            if let videoDevice = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
               let videoInput = try? AVCaptureDeviceInput(device: videoDevice),
               self.session.canAddInput(videoInput) {
                self.session.addInput(videoInput)
            }

            if let audioDevice = AVCaptureDevice.default(for: .audio),
               let audioInput = try? AVCaptureDeviceInput(device: audioDevice),
               self.session.canAddInput(audioInput) {
                self.session.addInput(audioInput)
            }

            if self.session.canAddOutput(self.movieOutput) {
                self.session.addOutput(self.movieOutput)
            }

            self.session.commitConfiguration()
            self.session.startRunning()
            DispatchQueue.main.async {
                self.isRunning = true
                if !self.landscapeLocked {
                    self.updateRotationFromDevice()
                }
            }
        }
    }

    func stopSession() {
        sessionQueue.async {
            if self.session.isRunning {
                self.session.stopRunning()
                DispatchQueue.main.async { self.isRunning = false }
            }
        }
    }

    func flipCamera() {
        guard !isRecording else { return }
        usingFrontCamera.toggle()
        sessionQueue.async {
            self.session.beginConfiguration()
            for input in self.session.inputs {
                if let devInput = input as? AVCaptureDeviceInput, devInput.device.hasMediaType(.video) {
                    self.session.removeInput(devInput)
                }
            }
            let pos: AVCaptureDevice.Position = self.usingFrontCamera ? .front : .back
            if let dev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: pos),
               let input = try? AVCaptureDeviceInput(device: dev),
               self.session.canAddInput(input) {
                self.session.addInput(input)
            }
            self.session.commitConfiguration()
            DispatchQueue.main.async {
                if !self.landscapeLocked {
                    self.updateRotationFromDevice()
                }
            }
        }
    }

    func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        guard session.isRunning, !movieOutput.isRecording else { return }
        if let connection = movieOutput.connection(with: .video),
           connection.isVideoRotationAngleSupported(currentVideoAngle) {
            connection.videoRotationAngle = currentVideoAngle
        }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("vj_pending", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let url = dir.appendingPathComponent("vj_\(formatter.string(from: Date())).mov")
        movieOutput.startRecording(to: url, recordingDelegate: self)

        elapsedSeconds = 0
        isRecording = true
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.elapsedSeconds += 1
            self.audioLevel = Float.random(in: 0.25...0.95)
        }
    }

    private func stopRecording() {
        timer?.invalidate()
        timer = nil
        audioLevel = 0
        if movieOutput.isRecording {
            movieOutput.stopRecording()
        }
    }
}

extension CameraRecorder: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(
        _ output: AVCaptureFileOutput,
        didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection],
        error: Error?
    ) {
        DispatchQueue.main.async {
            self.isRecording = false
            if error == nil {
                self.lastRecordedURL = outputFileURL
            }
        }
    }
}

struct CameraPreviewLayerView: UIViewRepresentable {
    let session: AVCaptureSession
    var videoAngle: CGFloat = 90
    var isFrontCamera: Bool = true

    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        var isFrontCamera: Bool = true

        override func layoutSubviews() {
            super.layoutSubviews()
            syncOrientation()
        }

        func syncOrientation() {
            guard let scene = window?.windowScene,
                  let connection = previewLayer.connection else { return }
            let angle: CGFloat
            switch scene.interfaceOrientation {
            case .landscapeRight:
                angle = isFrontCamera ? 180 : 0
            case .landscapeLeft:
                angle = isFrontCamera ? 0 : 180
            case .portraitUpsideDown:
                angle = 270
            default:
                angle = 90
            }
            if connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
        }
    }

    func makeUIView(context: Context) -> PreviewUIView {
        let v = PreviewUIView()
        v.backgroundColor = .black
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        v.isFrontCamera = isFrontCamera
        return v
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {
        uiView.previewLayer.session = session
        uiView.isFrontCamera = isFrontCamera
        if let connection = uiView.previewLayer.connection {
            // Only override with manual angle when in portrait interface;
            // in landscape interface let the scene orientation drive the preview so it stays upright.
            if let scene = uiView.window?.windowScene, scene.interfaceOrientation.isLandscape {
                uiView.syncOrientation()
            } else if connection.isVideoRotationAngleSupported(videoAngle) {
                connection.videoRotationAngle = videoAngle
            }
        }
    }
}
