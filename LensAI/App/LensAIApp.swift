import SwiftUI

@main
struct LensAIApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var camera = CameraManager()

    var body: some Scene {
        WindowGroup {
            CameraView(camera: camera)
                .preferredColorScheme(.dark)
                .onChange(of: scenePhase) { phase in
                    switch phase {
                    case .active: camera.resumeIfAuthorized()
                    case .inactive, .background: camera.stopSession()
                    @unknown default: camera.stopSession()
                    }
                }
        }
    }
}
