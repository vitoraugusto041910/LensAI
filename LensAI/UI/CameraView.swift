import SwiftUI
import AVFoundation
import UIKit

struct CameraView: View {
    @ObservedObject var camera: CameraManager
    @State private var orientation: AVCaptureVideoOrientation = .portrait

    var body: some View {
        ZStack {
            CameraPreview(
                session: camera.session,
                orientation: orientation,
                isFrontCamera: camera.cameraPosition == .front,
                onViewportSize: camera.updatePreviewSize
            ).ignoresSafeArea()
            CameraWebOverlay(camera: camera).ignoresSafeArea()
        }
        .background(Color.black)
        .preferredColorScheme(.dark)
        .onAppear {
            camera.start()
            updateOrientation(UIDevice.current.orientation)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            updateOrientation(UIDevice.current.orientation)
        }
    }

    private func updateOrientation(_ deviceOrientation: UIDeviceOrientation) {
        switch deviceOrientation {
        case .landscapeLeft: orientation = .landscapeRight
        case .landscapeRight: orientation = .landscapeLeft
        case .portraitUpsideDown: orientation = .portraitUpsideDown
        default: orientation = .portrait
        }
        camera.updateOrientation(orientation)
    }
}
