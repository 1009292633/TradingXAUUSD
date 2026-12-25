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

    func fetchLatestConfig(baseRawURL: String) async -> Bool {
        let trimmed = cleanBaseURL(baseRawURL)
        guard !trimmed.isEmpty, let url = URL(string: "\(trimmed)/docs/remote_config.json") else {
            return false
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 6
        req.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let decoded = try? JSONDecoder().decode(RemoteConfigPayload.self, from: data)
        else { return false }

        self.config = decoded
        UserDefaults.standard.set(data, forKey: cacheKey)
        return true
    }

    func checkForUpdate(baseRawURL: String) async throws -> RemoteVersionInfo {
        let trimmed = cleanBaseURL(baseRawURL)
        guard !trimmed.isEmpty, let url = URL(string: "\(trimmed)/docs/version.json") else {
            throw GoldServiceError.invalidURL
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw GoldServiceError.badServerResponse(http.statusCode, "无法读取远程版本文件")
        }
        return try JSONDecoder().decode(RemoteVersionInfo.self, from: data)
    }

    private func cleanBaseURL(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
}
