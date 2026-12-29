import AVFoundation
import SwiftUI

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    let orientation: AVCaptureVideoOrientation
    let isFrontCamera: Bool
    let onViewportSize: (CGSize) -> Void

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        view.onViewportSize = onViewportSize
        configurePreviewConnection(view.previewLayer.connection)
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        uiView.previewLayer.session = session
        uiView.onViewportSize = onViewportSize
        configurePreviewConnection(uiView.previewLayer.connection)
        uiView.reportViewportSize()
    }

    private func configurePreviewConnection(_ connection: AVCaptureConnection?) {
        guard let connection else { return }
        if connection.isVideoOrientationSupported { connection.videoOrientation = orientation }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = isFrontCamera
        }
    }
}

final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    var onViewportSize: ((CGSize) -> Void)?
    private var lastReportedSize = CGSize.zero

    override func layoutSubviews() {
        super.layoutSubviews()
        reportViewportSize()
    }

    func reportViewportSize() {
        let size = bounds.size
        guard size.width > 0, size.height > 0,
              abs(size.width - lastReportedSize.width) > 0.5 || abs(size.height - lastReportedSize.height) > 0.5 else { return }
        lastReportedSize = size
        onViewportSize?(size)
    }
}
