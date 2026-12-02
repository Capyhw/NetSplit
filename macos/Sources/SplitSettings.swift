import Foundation

struct SplitSettings: Codable, Equatable, Sendable {
    var proxyHost: String
    var proxyPort: Int
    var probeHost: String
    var ethernetService: String
    var wifiService: String
    var ethernetHosts: [String] = []
    var showInMenuBar = true
    var hideDockWhenClosed = true

    static let `default` = SplitSettings(
        proxyHost: "",
        proxyPort: 0,
        probeHost: "",
        ethernetService: "",
        wifiService: ""
    )

    static var configDir: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/net-split")
    }

    static var configFile: URL {
        configDir.appendingPathComponent("config.json")
    }

    var usesProxy: Bool {
        !proxyHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var proxyPortValue: UInt16 {
        let clamped = min(max(proxyPort, 1), 65535)
        return UInt16(clamped)
    }

    var proxyDisplay: String {
        let host = proxyHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { return "直连 GitLab" }
        if proxyPort < 1 { return host }
        return "\(host):\(proxyPortValue)"
    }

    var ethernetHostsText: String {
        get { ethernetHosts.joined(separator: "\n") }
        set { ethernetHosts = newValue.components(separatedBy: .newlines) }
    }

    var invalidEthernetHost: String? {
        ethernetHosts.first { host in
            let name = host.hasSuffix(".") ? host.dropLast() : host[...]
            return name.isEmpty || name.utf8.count > 253 ||
                !name.split(separator: ".", omittingEmptySubsequences: false).allSatisfy {
                    $0.wholeMatch(of: #/[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?/#) != nil
                }
        }
    }

    func normalized() -> SplitSettings {
        var next = self
        next.proxyHost = proxyHost.trimmingCharacters(in: .whitespacesAndNewlines)
        next.probeHost = probeHost.trimmingCharacters(in: .whitespacesAndNewlines)
        next.ethernetService = ethernetService.trimmingCharacters(in: .whitespacesAndNewlines)
        next.wifiService = wifiService.trimmingCharacters(in: .whitespacesAndNewlines)
        var seenHosts: Set<String> = []
        next.ethernetHosts = ethernetHosts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty && seenHosts.insert($0).inserted }
        if next.proxyHost.isEmpty {
            next.proxyPort = 0
        } else if next.proxyPort < 1 || next.proxyPort > 65535 {
            next.proxyPort = 0
        }
        return next
    }

    static func load() -> SplitSettings {
        let url = configFile
        guard let data = try? Data(contentsOf: url),
              let loaded = try? JSONDecoder().decode(SplitSettings.self, from: data) else {
            return .default
        }
        return loaded.normalized()
    }

    func save() throws {
        let value = normalized()
        try FileManager.default.createDirectory(at: Self.configDir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(value)
        try data.write(to: Self.configFile, options: .atomic)
    }
}

extension SplitSettings {
    // 旧配置没有显示选项时使用默认值，保留原有网络配置。
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        proxyHost = try values.decode(String.self, forKey: .proxyHost)
        proxyPort = try values.decode(Int.self, forKey: .proxyPort)
        probeHost = try values.decode(String.self, forKey: .probeHost)
        ethernetService = try values.decode(String.self, forKey: .ethernetService)
        wifiService = try values.decode(String.self, forKey: .wifiService)
        ethernetHosts = try values.decodeIfPresent([String].self, forKey: .ethernetHosts) ?? []
        showInMenuBar = try values.decodeIfPresent(Bool.self, forKey: .showInMenuBar) ?? true
        hideDockWhenClosed = try values.decodeIfPresent(Bool.self, forKey: .hideDockWhenClosed) ?? true
    }
}
