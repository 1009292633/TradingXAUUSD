import Foundation

struct RemoteVersionInfo: Codable, Equatable {
    let version: String
    let build: Int
    let date: String
    let notes: String
    let downloadURL: String
    let sideStoreSourceURL: String?
}

struct RemoteConfigPayload: Codable, Equatable {
    struct AIThresholds: Codable, Equatable {
        let criBearThreshold: Double
        let strBullThreshold: Double
        let strMaxCriThreshold: Double
    }
    struct DXYThresholds: Codable, Equatable {
        let bearishPercent: Double
        let bullishPercent: Double
    }
    let schemaVersion: Int
    let updatedAt: String
    let ai: AIThresholds
    let dxy: DXYThresholds

    static let `default` = RemoteConfigPayload(
        schemaVersion: 1,
        updatedAt: "builtin",
        ai: AIThresholds(criBearThreshold: 55.0, strBullThreshold: 60.0, strMaxCriThreshold: 42.0),
        dxy: DXYThresholds(bearishPercent: -0.15, bullishPercent: 0.08)
    )
}

@MainActor
final class RemoteConfigService {
    static let shared = RemoteConfigService()
    private let cacheKey = "cachedRemoteConfigV1"

    private(set) var config: RemoteConfigPayload

    private init() {
        if let data = UserDefaults.standard.data(forKey: cacheKey),
           let decoded = try? JSONDecoder().decode(RemoteConfigPayload.self, from: data) {
            self.config = decoded
        } else {
            self.config = .default
        }
    }

    var localBuild: Int {
        Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1") ?? 1
    }

    var localVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    private func candidateBases(from raw: String) -> [String] {
        let cleaned = cleanBaseURL(raw)
        var bases: [String] = []
        // Auto-add fast jsDelivr mirrors for raw.githubusercontent.com (reliable in mainland China)
        if cleaned.hasPrefix("https://raw.githubusercontent.com/") {
            let suffix = cleaned.replacingOccurrences(of: "https://raw.githubusercontent.com/", with: "")
            let parts = suffix.split(separator: "/").map(String.init)
            if parts.count >= 3 {
                let owner = parts[0]
                let repo = parts[1]
                let branch = parts[2]
                bases.append("https://fastly.jsdelivr.net/gh/\(owner)/\(repo)@\(branch)")
                bases.append("https://cdn.jsdelivr.net/gh/\(owner)/\(repo)@\(branch)")
            }
        }
        if !cleaned.isEmpty {
            bases.append(cleaned)
        }
        return bases
    }

    func fetchLatestConfig(baseRawURL: String) async -> Bool {
        for base in candidateBases(from: baseRawURL) {
            guard let url = URL(string: "\(base)/docs/remote_config.json") else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 5
            req.cachePolicy = .reloadIgnoringLocalCacheData
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse,
               (200...299).contains(http.statusCode),
               let decoded = try? JSONDecoder().decode(RemoteConfigPayload.self, from: data) {
                self.config = decoded
                UserDefaults.standard.set(data, forKey: cacheKey)
                return true
            }
        }
        return false
    }

    func checkForUpdate(baseRawURL: String) async throws -> RemoteVersionInfo {
        var lastError: Error = GoldServiceError.invalidURL
        for base in candidateBases(from: baseRawURL) {
            guard let url = URL(string: "\(base)/docs/version.json") else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 6
            req.cachePolicy = .reloadIgnoringLocalCacheData
            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    lastError = GoldServiceError.badServerResponse(http.statusCode, "无法读取远程版本文件")
                    continue
                }
                return try JSONDecoder().decode(RemoteVersionInfo.self, from: data)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private func cleanBaseURL(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
}
