import SwiftUI
import PhotosUI
import AVFoundation
import UIKit

struct CameraView: View {
    @ObservedObject var camera: CameraManager
    @StateObject private var updater = UpdateChecker()
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var selectedImage: UIImage?
    @State private var dismissedMessage: String?
    @State private var videoOrientation: AVCaptureVideoOrientation = .portrait
    @State private var showUpdateMessage = false

    var body: some View {
        ZStack {
            CameraPreview(session: camera.session, orientation: videoOrientation).ignoresSafeArea()
            compositionOverlay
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
            Task { await updater.check() }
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
        .alert("Atualização", isPresented: $showUpdateMessage) {
            Button("OK", role: .cancel) { }
        } message: { Text(updater.message) }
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
                Task {
                    await updater.check()
                    showUpdateMessage = true
                }
            } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9)).frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.15), lineWidth: 1))
                    .overlay(alignment: .topTrailing) {
                        if updater.hasUpdate {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.system(size: 15, weight: .bold)).foregroundStyle(.red)
                                .background(.white, in: Circle()).offset(x: 3, y: -3)
                        }
                    }
            }
            .accessibilityLabel(updater.hasUpdate ? "Atualização disponível" : "Verificar atualizações")
        }
        .foregroundStyle(.white)
    }

    private var status: some View {
        HStack(spacing: 8) {
            Circle().fill(isReady ? Color(red: 1, green: 0.82, blue: 0.16) : .white.opacity(0.5)).frame(width: 6, height: 6)
            Text(camera.suggestion.map(compositionText) ?? statusText).font(.system(size: 11, weight: .medium)).tracking(0.5)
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

    private var compositionOverlay: some View {
        GeometryReader { geometry in
            if let suggestion = camera.suggestion {
                let box = suggestion.subject
                let frame = CGRect(x: box.minX * geometry.size.width,
                                   y: (1 - box.maxY) * geometry.size.height,
                                   width: box.width * geometry.size.width,
                                   height: box.height * geometry.size.height)
                let targetX = suggestion.targetX * geometry.size.width
                ZStack {
                    Path { path in
                        path.move(to: CGPoint(x: targetX, y: geometry.size.height * 0.14))
                        path.addLine(to: CGPoint(x: targetX, y: geometry.size.height * 0.86))
                    }
                    .stroke(Color.yellow.opacity(0.42), style: StrokeStyle(lineWidth: 1, dash: [5, 7]))
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.yellow, lineWidth: 2)
                        .frame(width: max(frame.width, 56), height: max(frame.height, 72))
                        .position(x: frame.midX, y: frame.midY)
                    Circle().fill(Color.yellow).frame(width: 8, height: 8)
                        .position(x: targetX, y: geometry.size.height * 0.5)
                }
                .animation(.easeOut(duration: 0.16), value: suggestion.subject)
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }

    private func compositionText(_ suggestion: CompositionSuggestion) -> String {
        switch suggestion.move {
        case .left: return "Mova o celular para a esquerda"
        case .right: return "Mova o celular para a direita"
        case .up: return "Incline o celular para cima"
        case .down: return "Incline o celular para baixo"
        case .hold: return "Boa composição · mantenha"
        }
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
