import Foundation
import Combine

@MainActor
final class UpdateChecker: ObservableObject {
    @Published private(set) var hasUpdate = false
    @Published private(set) var message = ""

    func check() async {
        guard let url = URL(string: "https://api.github.com/repos/vitoraugusto041910/LensAI/releases/tags/lensai-latest") else { return }
        do {
            var request = URLRequest(url: url)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("LensAI iOS", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                message = "Não foi possível verificar atualizações agora."
                return
            }
            let release = try JSONDecoder().decode(Release.self, from: data)
            let pattern = #"Build:\s*(\d+)"#
            let latest = release.body.range(of: pattern, options: .regularExpression)
                .flatMap { Int(String(release.body[$0]).replacingOccurrences(of: "Build:", with: "").trimmingCharacters(in: .whitespacesAndNewlines)) } ?? 0
            let installed = Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1") ?? 1
            hasUpdate = latest > installed
            message = hasUpdate
                ? "Há uma versão mais nova. O iOS exige reinstalá-la pelo Sideloadly."
                : "O LensAI já está atualizado."
        } catch {
            message = "Não foi possível verificar atualizações agora."
        }
    }

    private struct Release: Decodable { let body: String }
}
