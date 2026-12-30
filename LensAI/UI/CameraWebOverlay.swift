import Combine
import PhotosUI
import SwiftUI
import UIKit
import WebKit

struct CameraWebOverlay: UIViewRepresentable {
    @ObservedObject var camera: CameraManager

    func makeCoordinator() -> Coordinator { Coordinator(camera: camera) }

    func makeUIView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "lensCamera")
        let configuration = WKWebViewConfiguration()
        configuration.userContentController = controller
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.navigationDelegate = context.coordinator
        context.coordinator.webView = webView
        context.coordinator.observeCamera()
        context.coordinator.loadInterface()
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        private let camera: CameraManager
        private var subscriptions = Set<AnyCancellable>()
        weak var webView: WKWebView?
        private let updateKey = "lensai_ota_ui_build_v1"
        private let manifestURL = URL(string: "https://api.github.com/repos/vitoraugusto041910/LensAI/releases/tags/lensai-latest")!

        init(camera: CameraManager) { self.camera = camera }

        func observeCamera() {
            camera.$suggestion.receive(on: DispatchQueue.main).sink { [weak self] suggestion in
                guard let self else { return }
                let rect = suggestion?.subject ?? .zero
                self.call("lensAIFrame", FramePayload(rect, target: suggestion?.targetFrame ?? rect,
                                                       isReliable: suggestion?.isReliable ?? false,
                                                       horizonAngle: suggestion?.horizonAngle))
            }.store(in: &subscriptions)
            camera.$state.receive(on: DispatchQueue.main).sink { [weak self] state in
                self?.call("lensAIStatus", Self.statusText(state))
            }.store(in: &subscriptions)
            camera.$zoomFactor.combineLatest(camera.$zoomStops).receive(on: DispatchQueue.main).sink { [weak self] factor, stops in
                self?.call("lensAIZoom", ZoomPayload(factor: factor, stops: stops))
            }.store(in: &subscriptions)
            camera.$aspectRatio.receive(on: DispatchQueue.main).sink { [weak self] ratio in
                self?.call("lensAIAspectRatio", ratio.rawValue)
            }.store(in: &subscriptions)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let action = body["action"] as? String else { return }
            switch action {
            case "capture": camera.capturePhoto()
            case "switch": camera.switchCamera()
            case "zoom":
                if let factor = body["factor"] as? Double { camera.setZoom(factor) }
            case "aspect":
                if let value = body["value"] as? String ?? body["factor"] as? String,
                   let ratio = PhotoAspectRatio(rawValue: value) { camera.setAspectRatio(ratio) }
            case "gallery": presentPhotoPicker()
            case "update": Task { await checkUpdate(apply: true) }
            case "check": Task { await checkUpdate(apply: false) }
            default: break
            }
        }

        private func presentPhotoPicker() {
            var configuration = PHPickerConfiguration(photoLibrary: .shared())
            configuration.filter = .images
            configuration.selectionLimit = 1
            let picker = PHPickerViewController(configuration: configuration)
            picker.delegate = self
            topController()?.present(picker, animated: true)
        }

        private func topController() -> UIViewController? {
            var controller = webView?.window?.rootViewController
            while let presented = controller?.presentedViewController { controller = presented }
            return controller
        }

        func loadInterface() {
            if let otaURL = validOTAURL() {
                webView?.loadFileURL(otaURL, allowingReadAccessTo: otaURL.deletingLastPathComponent())
            } else if let bundled = Bundle.main.url(forResource: "index", withExtension: "html") {
                webView?.loadFileURL(bundled, allowingReadAccessTo: bundled.deletingLastPathComponent())
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            call("lensAIStatus", Self.statusText(camera.state))
            let suggestion = camera.suggestion
            let rect = suggestion?.subject ?? .zero
            call("lensAIFrame", FramePayload(rect, target: suggestion?.targetFrame ?? rect,
                                              isReliable: suggestion?.isReliable ?? false,
                                              horizonAngle: suggestion?.horizonAngle))
            call("lensAIZoom", ZoomPayload(factor: camera.zoomFactor, stops: camera.zoomStops))
            call("lensAIAspectRatio", camera.aspectRatio.rawValue)
            Task { await checkUpdate(apply: false) }
        }

        private static func statusText(_ state: CameraManager.State) -> String {
            switch state {
            case .ready: return "Análise local ativa"
            case .saving: return "Salvando fotografia"
            case .saved: return "Fotografia salva"
            case .denied(let message), .failed(let message): return message
            case .idle, .requestingPermission: return "Preparando câmera"
            }
        }

        private func validOTAURL() -> URL? {
            guard let url = otaURL(), let html = try? String(contentsOf: url, encoding: .utf8),
                  html.contains("window.LENSAI_UI_VERSION") && html.contains("</html>") else { return nil }
            if let build = uiBuild(html), build < bundledBuild() {
                try? FileManager.default.removeItem(at: url)
                return nil
            }
            return url
        }

        private func uiBuild(_ html: String) -> Int? {
            let pattern = #"window\.LENSAI_UI_VERSION\s*=\s*"(\d+)""#
            guard let range = html.range(of: pattern, options: .regularExpression) else { return nil }
            let digits = html[range].filter(\.isNumber)
            return Int(digits)
        }

        private func bundledBuild() -> Int {
            guard let url = Bundle.main.url(forResource: "index", withExtension: "html"),
                  let html = try? String(contentsOf: url, encoding: .utf8) else { return 0 }
            return uiBuild(html) ?? 0
        }

        private func otaURL() -> URL? {
            guard let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
            try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            return root.appendingPathComponent("lensai-interface.html")
        }

        private struct Release: Decodable {
            struct Asset: Decodable { let name: String; let browser_download_url: URL }
            let body: String?
            let assets: [Asset]
        }

        private struct FramePayload: Encodable {
            let x: Double
            let y: Double
            let width: Double
            let height: Double
            let isReliable: Bool
            let targetX: Double
            let targetY: Double
            let targetWidth: Double
            let targetHeight: Double
            let horizonAngle: Double?

            init(_ rect: CGRect, target: CGRect, isReliable: Bool, horizonAngle: CGFloat?) {
                func finite(_ value: CGFloat) -> Double { value.isFinite ? Double(value) : 0 }
                x = finite(rect.minX)
                y = finite(rect.minY)
                width = finite(rect.width)
                height = finite(rect.height)
                self.isReliable = isReliable
                targetX = finite(target.minX)
                targetY = finite(target.minY)
                targetWidth = finite(target.width)
                targetHeight = finite(target.height)
                self.horizonAngle = horizonAngle.flatMap { $0.isFinite ? Double($0) : nil }
            }
        }

        private struct UpdatePayload: Encodable {
            let available: Bool
            let apply: Bool
            let message: String
        }

        private struct ZoomPayload: Encodable {
            let factor: Double
            let stops: [Double]
        }

        private func checkUpdate(apply: Bool) async {
            do {
                var request = URLRequest(url: manifestURL, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 20)
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                request.setValue("LensAI iOS updater", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.http }
                let release = try JSONDecoder().decode(Release.self, from: data)
                let body = release.body ?? ""
                let pattern = #"UI-Build:\s*(\d+)"#
                let latest = body.range(of: pattern, options: .regularExpression)
                    .flatMap { Int(String(body[$0]).replacingOccurrences(of: "UI-Build:", with: "").trimmingCharacters(in: .whitespaces)) } ?? 0
                let current = max(UserDefaults.standard.integer(forKey: updateKey), bundledBuild())
                let available = latest > current
                call("lensAIUpdateState", UpdatePayload(available: available, apply: apply,
                                                         message: available ? "Há atualização de interface disponível." : "LensAI atualizado."))
                guard apply, available,
                      let assetURL = release.assets.first(where: { $0.name == "LensAI-UI.html" })?.browser_download_url else { return }
                let (htmlData, htmlResponse) = try await URLSession.shared.data(from: assetURL)
                guard (htmlResponse as? HTTPURLResponse)?.statusCode == 200,
                      let html = String(data: htmlData, encoding: .utf8),
                      htmlData.count > 1000,
                      html.contains("window.LENSAI_UI_VERSION = \"\(latest)\""),
                      html.contains("</html>"), let destination = otaURL() else { throw UpdateError.invalid }
                try htmlData.write(to: destination, options: .atomic)
                UserDefaults.standard.set(latest, forKey: updateKey)
                webView?.loadFileURL(destination, allowingReadAccessTo: destination.deletingLastPathComponent())
            } catch {
                if apply { call("lensAIUpdateState", UpdatePayload(available: false, apply: true, message: "Não foi possível baixar a atualização.")) }
            }
        }

        private func call<Value: Encodable>(_ function: String, _ value: Value) {
            guard let data = try? JSONEncoder().encode(value), let json = String(data: data, encoding: .utf8) else { return }
            DispatchQueue.main.async { [weak self] in self?.webView?.evaluateJavaScript("window.\(function) && window.\(function)(\(json));") }
        }

        private enum UpdateError: Error { case http, invalid }
    }
}

extension CameraWebOverlay.Coordinator: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider,
              provider.canLoadObject(ofClass: UIImage.self) else { return }
        provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
            guard let image = object as? UIImage else { return }
            DispatchQueue.main.async {
                guard let self, let controller = self.topController() else { return }
                controller.present(PhotoPreviewController(image: image), animated: true)
            }
        }
    }
}

private final class PhotoPreviewController: UIViewController {
    private let image: UIImage
    init(image: UIImage) { self.image = image; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        let preview = UIImageView(image: image)
        preview.contentMode = .scaleAspectFit
        preview.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(preview)
        let close = UIButton(type: .system)
        close.setTitle("Fechar", for: .normal)
        close.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        close.addTarget(self, action: #selector(closePreview), for: .touchUpInside)
        close.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(close)
        NSLayoutConstraint.activate([
            preview.leadingAnchor.constraint(equalTo: view.leadingAnchor), preview.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            preview.topAnchor.constraint(equalTo: view.topAnchor), preview.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            close.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12), close.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20)
        ])
    }

    @objc private func closePreview() { dismiss(animated: true) }
}
