import Foundation

@main
enum UpdateTests {
    static func expectFailure(_ work: () throws -> Void) {
        do { try work(); fatalError("Expected rejection") } catch { }
    }

    static func payload(version: String = "v9.0.0", host: String = "github.com", prerelease: Bool = false, omitArchive: Bool = false) throws -> Data {
        let arch = UpdateChecker.architecture
        let names = ["NetSplit-9.0.0-macos-\(arch).zip", "shiyong-macos-\(arch).json"]
        return try JSONSerialization.data(withJSONObject: [
            "tag_name": version, "draft": false, "prerelease": prerelease,
            "assets": names.enumerated().compactMap { index, name -> [String: Any]? in
                if omitArchive && index == 0 { return nil }
                return ["name": name, "size": 100, "browser_download_url": "https://\(host)/Capyhw/NetSplit/releases/download/\(version)/\(name)"]
            }
        ])
    }

    static func main() async throws {
        guard case .available(let release) = try UpdateChecker.parseRelease(payload(), current: "0.5.3") else { fatalError("Valid release rejected") }
        for data in try [payload(host: "example.com"), payload(prerelease: true), payload(omitArchive: true), payload(version: "v9.0.0-beta")] {
            guard case .failed = try UpdateChecker.parseRelease(data, current: "0.5.3") else { fatalError("Invalid release accepted") }
        }
        guard case .upToDate = try UpdateChecker.parseRelease(payload(), current: "10.0.0") else { fatalError("Downgrade allowed") }
        try UpdateInstaller.validateArchiveEntries("NetSplit.app/\nNetSplit.app/Contents/MacOS/NetSplit\n")
        for path in ["/tmp/file", "../file", "NetSplit.app/../../file", "Another.app/file", ""] {
            expectFailure { try UpdateInstaller.validateArchiveEntries(path) }
        }
        precondition(!UpdateInstaller.supportsCurrentArchitecture(Data()))
        precondition(!UpdateInstaller.supportsCurrentArchitecture(Data([0xca, 0xfe, 0xba, 0xbe, 0xff, 0xff, 0xff, 0xff])))
        #if arch(arm64)
        let cpu: UInt8 = 12
        #else
        let cpu: UInt8 = 7
        #endif
        precondition(UpdateInstaller.supportsCurrentArchitecture(Data([0xcf, 0xfa, 0xed, 0xfe, cpu, 0, 0, 1])))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let sample = root.appendingPathComponent("sample")
        try Data("abc".utf8).write(to: sample)
        try UpdateInstaller.validateChecksum(sample, expected: "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        expectFailure { try UpdateInstaller.validateChecksum(sample, expected: String(repeating: "0", count: 64)) }
        let manifest: [String: Any] = ["schemaVersion": 1, "id": "net-split", "version": release.version,
            "platform": "macos", "arch": UpdateChecker.architecture, "asset": release.archive.name,
            "sha256": String(repeating: "a", count: 64), "bundleId": UpdateInstaller.bundleID,
            "appBundle": "NetSplit.app", "executable": "NetSplit"]
        let decoded = try JSONDecoder().decode(UpdateManifest.self, from: JSONSerialization.data(withJSONObject: manifest))
        try decoded.validate(for: release)
        var wrong = manifest
        wrong["bundleId"] = "other.app"
        let bad = try JSONDecoder().decode(UpdateManifest.self, from: JSONSerialization.data(withJSONObject: wrong))
        expectFailure { try bad.validate(for: release) }
        print("Update metadata, archive path, checksum and architecture checks passed")

        // 只在显式提供 Release JSON 和本地应用时下载真实包；从不替换或启动应用。
        if CommandLine.arguments.count == 3 {
            let json = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
            guard case .available(let live) = try UpdateChecker.parseRelease(json, current: "0.0.0") else { fatalError("No downloadable release") }
            let target = root.appendingPathComponent("网卡分流.app")
            try FileManager.default.copyItem(at: URL(fileURLWithPath: CommandLine.arguments[2]), to: target)
            let prepared = try await UpdateInstaller.prepare(live, target: target) { print($0) }
            defer { prepared.discard() }
            try UpdateInstaller.validateBundle(prepared.candidate, version: live.version)
            print("Real Release v\(live.version) downloaded, SHA-256 and code signature verified; original app untouched")
        }
    }
}
