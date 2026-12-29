import SwiftUI
import PhotosUI
import AVFoundation
import UIKit

struct CameraView: View {
    @ObservedObject var camera: CameraManager
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var selectedImage: UIImage?
    @State private var dismissedMessage: String?
    @State private var videoOrientation: AVCaptureVideoOrientation = .portrait

    var body: some View {
        ZStack {
            CameraPreview(session: camera.session, orientation: videoOrientation).ignoresSafeArea()
            LinearGradient(colors: [.black.opacity(0.48), .clear, .clear, .black.opacity(0.58)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                header
                Spacer()
                status
                controls
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 18)
        }
        .background(Color.black)
        .onAppear {
            camera.start()
            updateOrientation(UIDevice.current.orientation)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            updateOrientation(UIDevice.current.orientation)
        }
        .onChange(of: selectedPhoto) { item in
            guard let item else { return }
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else { return }
                selectedImage = image
            }
        }
        .sheet(isPresented: Binding(get: { selectedImage != nil }, set: { if !$0 { selectedImage = nil } })) {
            if let selectedImage {
                Image(uiImage: selectedImage).resizable().scaledToFit().background(.black).ignoresSafeArea()
            }
        }
        .alert("LensAI", isPresented: Binding(get: { message != nil }, set: { if !$0 { dismissedMessage = message } })) {
            Button("OK", role: .cancel) { }
        } message: { Text(message ?? "") }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text("LENS\(Text("AI").foregroundColor(Color(red: 1, green: 0.82, blue: 0.16)))")
                    .font(.system(size: 23, weight: .bold, design: .rounded)).tracking(1.8)
                Text("CÂMERA INTELIGENTE").font(.system(size: 9, weight: .semibold)).tracking(2.1).foregroundStyle(.white.opacity(0.62))
            }
            Spacer()
            Button {
                if let url = URL(string: "https://github.com/vitoraugusto041910/LensAI/releases/latest") {
                    UIApplication.shared.open(url)
                }
            } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9)).frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.15), lineWidth: 1))
            }
            .accessibilityLabel("Abrir a versão mais recente para atualizar")
        }
        .foregroundStyle(.white)
    }

    private var status: some View {
        HStack(spacing: 8) {
            Circle().fill(isReady ? Color(red: 1, green: 0.82, blue: 0.16) : .white.opacity(0.5)).frame(width: 6, height: 6)
            Text(statusText).font(.system(size: 11, weight: .medium)).tracking(0.5)
        }
        .foregroundStyle(.white.opacity(0.9))
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(.black.opacity(0.34), in: Capsule())
        .padding(.bottom, 25)
    }

    private var controls: some View {
        HStack(alignment: .center) {
            PhotosPicker(selection: $selectedPhoto, matching: .images) {
                Image(systemName: "photo.on.rectangle.angled").font(.system(size: 20, weight: .regular))
                    .foregroundStyle(.white.opacity(0.92)).frame(width: 52, height: 52)
                    .background(.ultraThinMaterial, in: Circle()).overlay(Circle().stroke(.white.opacity(0.16), lineWidth: 1))
            }
            .accessibilityLabel("Fotografias recentes")
            Spacer()
            Button { camera.capturePhoto() } label: {
                Circle().fill(.white).frame(width: 68, height: 68)
                    .overlay(Circle().stroke(.white.opacity(0.45), lineWidth: 5).padding(4))
                    .shadow(color: .black.opacity(0.24), radius: 12, y: 4)
            }
            .disabled(!isReady)
            .opacity(isReady ? 1 : 0.55)
            .accessibilityLabel("Capturar fotografia")
            Spacer()
            Button { camera.switchCamera() } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera").font(.system(size: 20, weight: .regular))
                    .foregroundStyle(.white.opacity(0.92)).frame(width: 52, height: 52)
                    .background(.ultraThinMaterial, in: Circle()).overlay(Circle().stroke(.white.opacity(0.16), lineWidth: 1))
            }
            .disabled(!isReady)
            .accessibilityLabel("Alternar câmera")
        }
        .padding(.horizontal, 2)
    }

    private var isReady: Bool { camera.state == .ready || camera.state == .saved }
    private var message: String? {
        switch camera.state {
        case .denied(let text), .failed(let text): return dismissedMessage == text ? nil : text
        default: return nil
        }
    }
    private var statusText: String {
        switch camera.state {
        case .idle, .requestingPermission: return "Preparando câmera"
        case .ready: return "Câmera pronta · composição livre"
        case .saving: return "Salvando fotografia"
        case .saved: return "Fotografia salva"
        case .denied: return "Acesso necessário"
        case .failed: return "Câmera indisponível"
        }
    }

    private func updateOrientation(_ deviceOrientation: UIDeviceOrientation) {
        let orientation: AVCaptureVideoOrientation
        switch deviceOrientation {
        case .landscapeLeft: orientation = .landscapeRight
        case .landscapeRight: orientation = .landscapeLeft
        case .portraitUpsideDown: orientation = .portraitUpsideDown
        default: orientation = .portrait
        }
        videoOrientation = orientation
        camera.updateOrientation(orientation)
    }
}
