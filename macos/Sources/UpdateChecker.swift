import Foundation

struct ReleaseAsset: Decodable, Sendable {
    let name: String
    let browser_download_url: URL
    let size: Int
}

struct ReleaseInfo: Sendable {
    let version: String
    let notes: String
    let archive: ReleaseAsset
    let manifest: ReleaseAsset
}

enum UpdateCheckResult {
    case upToDate
    case available(ReleaseInfo)
    case failed
}

enum UpdateChecker {
    static let repository = "Capyhw/NetSplit"
    #if arch(arm64)
    static let architecture = "arm64"
    #else
    static let architecture = "x64"
    #endif

    private struct Payload: Decodable {
        let tag_name: String
        let body: String?
        let draft: Bool
        let prerelease: Bool
        let assets: [ReleaseAsset]
    }

    static func currentVersion() -> String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func parseRelease(_ data: Data, current: String, architecture: String = architecture) throws -> UpdateCheckResult {
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        guard !payload.draft, !payload.prerelease else { return .failed }
        let version = Version.normalize(payload.tag_name)
        guard version.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil,
              payload.tag_name == "v\(version)" else { return .failed }
        guard Version.isNewer(version, than: current) else { return .upToDate }
        let archiveName = "NetSplit-\(version)-macos-\(architecture).zip"
        let manifestName = "shiyong-macos-\(architecture).json"
        let prefix = "https://github.com/\(repository)/releases/download/\(payload.tag_name)/"
        guard let archive = payload.assets.first(where: { $0.name == archiveName }),
              let manifest = payload.assets.first(where: { $0.name == manifestName }),
              archive.browser_download_url.absoluteString == prefix + archiveName,
              manifest.browser_download_url.absoluteString == prefix + manifestName,
              (1...134_217_728).contains(archive.size), (1...65_536).contains(manifest.size) else { return .failed }
        return .available(ReleaseInfo(version: version, notes: payload.body ?? "", archive: archive, manifest: manifest))
    }

    static func latestRelease() async -> UpdateCheckResult {
        guard let current = currentVersion(),
              let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest") else { return .failed }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("NetSplit/\(current)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return .failed }
            return try parseRelease(data, current: current)
        } catch { return .failed }
    }
}
