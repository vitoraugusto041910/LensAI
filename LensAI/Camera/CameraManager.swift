import AVFoundation
import Photos
import SwiftUI
import ImageIO

@MainActor
final class CameraManager: NSObject, ObservableObject {
    enum State: Equatable {
        case idle, requestingPermission, ready, saving, saved, denied(String), failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var cameraPosition: AVCaptureDevice.Position = .back
    @Published private(set) var suggestion: CompositionSuggestion?
    @Published private(set) var zoomFactor: Double = 1
    @Published private(set) var zoomStops: [Double] = [1]
    let session = AVCaptureSession()

    private let sessionQueue = DispatchQueue(label: "com.lensai.camera.session", qos: .userInitiated)
    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let analysisQueue = DispatchQueue(label: "com.lensai.camera.analysis", qos: .userInitiated)
    private let sceneAnalyzer = SceneAnalyzer()
    private var isConfigured = false
    private var activeCamera: AVCaptureDevice?
    private var captureDelegate: PhotoCaptureDelegate?
    private var currentOrientation: AVCaptureVideoOrientation = .portrait
    private var previewSize = CGSize.zero

    override init() {
        super.init()
        sceneAnalyzer.onSuggestion = { [weak self] suggestion in self?.suggestion = suggestion }
    }

    func start() {
        guard state != .requestingPermission else { return }
        state = .requestingPermission
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: configureAndStart()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor in
                    guard let self else { return }
                    if granted { self.configureAndStart() }
                    else { self.state = .denied("Permita o acesso à câmera em Ajustes para fotografar.") }
                }
            }
        case .denied, .restricted:
            state = .denied("Permita o acesso à câmera em Ajustes para fotografar.")
        @unknown default:
            state = .failed("Não foi possível verificar a permissão da câmera.")
        }
    }

    func resumeIfAuthorized() {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { return }
        if isConfigured { startRunning() } else { start() }
    }

    func stopSession() {
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
    }

    func switchCamera() {
        guard isConfigured else { return }
        let next: AVCaptureDevice.Position = cameraPosition == .back ? .front : .back
        sessionQueue.async { [weak self] in
            guard let self, let device = self.cameraDevice(position: next),
                  let input = try? AVCaptureDeviceInput(device: device) else { return }
            self.session.beginConfiguration()
            if let current = self.session.inputs.compactMap({ $0 as? AVCaptureDeviceInput }).first {
                self.session.removeInput(current)
            }
            if self.session.canAddInput(input) {
                self.session.addInput(input)
                self.activeCamera = device
                self.publishZoomState(for: device, preferredFactor: 1)
                DispatchQueue.main.async {
                    self.cameraPosition = next
                    self.updateSceneAnalyzerConfiguration()
                }
            }
            self.session.commitConfiguration()
        }
    }

    func setZoom(_ factor: Double) {
        guard factor.isFinite, factor > 0 else { return }
        sessionQueue.async { [weak self] in
            guard let self, let device = self.activeCamera else { return }
            do {
                try device.lockForConfiguration()
                let target = min(max(CGFloat(factor), device.minAvailableVideoZoomFactor), device.maxAvailableVideoZoomFactor)
                device.videoZoomFactor = target
                device.unlockForConfiguration()
                DispatchQueue.main.async { self.zoomFactor = Double(target) }
            } catch {
                DispatchQueue.main.async { self.state = .failed("Não foi possível ajustar o zoom.") }
            }
        }
    }

    func updateOrientation(_ orientation: AVCaptureVideoOrientation) {
        currentOrientation = orientation
        updateSceneAnalyzerConfiguration()
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if let connection = self.photoOutput.connection(with: .video), connection.isVideoOrientationSupported {
                connection.videoOrientation = orientation
            }
            if let connection = self.videoOutput.connection(with: .video), connection.isVideoOrientationSupported {
                // Keep analysis buffers in sensor orientation; Vision applies the display rotation once.
                connection.videoOrientation = .landscapeRight
                if connection.isVideoMirroringSupported {
                    connection.automaticallyAdjustsVideoMirroring = false
                    connection.isVideoMirrored = false
                }
            }
        }
    }

    func updatePreviewSize(_ size: CGSize) {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return }
        guard abs(size.width - previewSize.width) > 0.5 || abs(size.height - previewSize.height) > 0.5 else { return }
        previewSize = size
        updateSceneAnalyzerConfiguration()
    }

    private func updateSceneAnalyzerConfiguration() {
        let orientation: CGImagePropertyOrientation
        switch currentOrientation {
        case .portrait: orientation = .right
        case .portraitUpsideDown: orientation = .left
        case .landscapeLeft: orientation = .down
        case .landscapeRight: orientation = .up
        @unknown default: orientation = .right
        }
        sceneAnalyzer.setConfiguration(orientation: orientation, isMirrored: cameraPosition == .front, previewSize: previewSize)
    }

    func capturePhoto() {
        guard isConfigured, state == .ready || state == .saved else { return }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] status in
            Task { @MainActor in
                guard let self else { return }
                guard status == .authorized || status == .limited else {
                    self.state = .denied("Permita que LensAI adicione fotos à biblioteca em Ajustes.")
                    return
                }
                self.state = .saving
                let settings = AVCapturePhotoSettings()
                settings.photoQualityPrioritization = self.photoOutput.maxPhotoQualityPrioritization
                let delegate = PhotoCaptureDelegate { [weak self] result in
                    Task { @MainActor in
                        guard let self else { return }
                        self.captureDelegate = nil
                        switch result {
                        case .success(let data): self.save(data)
                        case .failure(let error): self.state = .failed(error.localizedDescription)
                        }
                    }
                }
                self.captureDelegate = delegate
                self.photoOutput.capturePhoto(with: settings, delegate: delegate)
            }
        }
    }

    private func configureAndStart() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.isConfigured {
                self.session.beginConfiguration()
                self.session.sessionPreset = .photo
                guard let device = self.cameraDevice(position: self.cameraPosition),
                      let input = try? AVCaptureDeviceInput(device: device), self.session.canAddInput(input),
                      self.session.canAddOutput(self.photoOutput) else {
                    self.session.commitConfiguration()
                    DispatchQueue.main.async { self.state = .failed("Câmera indisponível neste dispositivo.") }
                    return
                }
                self.session.addInput(input)
                self.session.addOutput(self.photoOutput)
                self.videoOutput.alwaysDiscardsLateVideoFrames = true
                self.videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                if self.session.canAddOutput(self.videoOutput) {
                    self.session.addOutput(self.videoOutput)
                    self.videoOutput.setSampleBufferDelegate(self.sceneAnalyzer, queue: self.analysisQueue)
                }
                self.photoOutput.maxPhotoQualityPrioritization = .quality
                self.session.commitConfiguration()
                self.activeCamera = device
                self.publishZoomState(for: device, preferredFactor: 1)
                self.isConfigured = true
            }
            self.startRunning()
        }
    }

    private func cameraDevice(position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        let types: [AVCaptureDevice.DeviceType] = position == .back
            ? [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
            : [.builtInTrueDepthCamera, .builtInWideAngleCamera]
        let discovery = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: position)
        for type in types {
            if let device = discovery.devices.first(where: { $0.deviceType == type }) { return device }
        }
        return nil
    }

    private func publishZoomState(for device: AVCaptureDevice, preferredFactor: CGFloat) {
        let minimum = device.minAvailableVideoZoomFactor
        let maximum = min(device.maxAvailableVideoZoomFactor, device.activeFormat.videoMaxZoomFactor)
        let stops = [0.5, 1.0, 2.0, 5.0].filter { CGFloat($0) >= minimum - 0.01 && CGFloat($0) <= maximum + 0.01 }
        let availableStops = stops.isEmpty ? [Double(minimum)] : stops
        let factor = min(max(preferredFactor, minimum), maximum)
        DispatchQueue.main.async {
            self.zoomStops = availableStops
            self.zoomFactor = Double(factor)
        }
    }

    private func startRunning() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.session.isRunning { self.session.startRunning() }
            DispatchQueue.main.async { self.state = .ready }
        }
    }

    private func save(_ data: Data) {
        PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: data, options: nil)
        } completionHandler: { [weak self] success, error in
            Task { @MainActor in
                self?.state = success ? .saved : .failed(error?.localizedDescription ?? "Não foi possível salvar a fotografia.")
            }
        }
    }
}

private final class PhotoCaptureDelegate: NSObject, AVCapturePhotoCaptureDelegate {
    private let completion: (Result<Data, Error>) -> Void
    init(completion: @escaping (Result<Data, Error>) -> Void) { self.completion = completion }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error { completion(.failure(error)); return }
        guard let data = photo.fileDataRepresentation() else {
            completion(.failure(CameraError.emptyPhoto)); return
        }
        completion(.success(data))
    }

    private enum CameraError: LocalizedError {
        case emptyPhoto
        var errorDescription: String? { "A câmera não retornou os dados da fotografia." }
    }
}
