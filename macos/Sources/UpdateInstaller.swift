import AppKit
import CryptoKit
import Foundation

struct UpdateError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct UpdateManifest: Decodable {
    let schemaVersion: Int
    let id: String
    let version: String
    let platform: String
    let arch: String
    let asset: String
    let sha256: String
    let bundleId: String
    let appBundle: String
    let executable: String

    func validate(for release: ReleaseInfo) throws {
        guard schemaVersion == 1, id == "net-split", version == release.version,
              platform == "macos", arch == UpdateChecker.architecture,
              asset == release.archive.name, bundleId == UpdateInstaller.bundleID,
              appBundle == "NetSplit.app", executable == "NetSplit",
              sha256.range(of: "^[0-9a-fA-F]{64}$", options: .regularExpression) != nil else {
            throw UpdateError(message: "更新清单不匹配，请稍后重新检查更新。")
        }
    }
}

struct PreparedUpdate: Sendable {
    let directory: URL
    let target: URL
    let originalIdentity: String
    var candidate: URL { directory.appendingPathComponent("NetSplit.app") }
    func discard() { try? FileManager.default.removeItem(at: directory) }
}

enum UpdateInstaller {
    static let bundleID = "com.weiyuhang.netsplit"
    private static let fm = FileManager.default

    static func run(_ command: String, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: command)
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateError(message: "更新校验或文件操作失败（\(URL(fileURLWithPath: command).lastPathComponent)），原应用未替换。") }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func validateArchiveEntries(_ entries: String) throws {
        let paths = entries.split(separator: "\n", omittingEmptySubsequences: true)
        guard !paths.isEmpty, paths.allSatisfy({ path in
            let parts = path.split(separator: "/", omittingEmptySubsequences: false)
            return parts.first == "NetSplit.app" && !parts.contains("..") && !parts.contains(".") && !path.contains("\\")
        }) else { throw UpdateError(message: "更新包目录不合法，已停止安装。") }
    }

    static func validateBundle(_ app: URL, version: String) throws {
        let infoURL = app.appendingPathComponent("Contents/Info.plist")
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: infoURL), format: nil) as? [String: Any]
        guard plist?["CFBundleIdentifier"] as? String == bundleID,
              plist?["CFBundleShortVersionString"] as? String == version,
              plist?["CFBundleExecutable"] as? String == "NetSplit",
              fm.isExecutableFile(atPath: app.appendingPathComponent("Contents/MacOS/NetSplit").path) else {
            throw UpdateError(message: "下载的应用标识或版本不匹配，已停止安装。")
        }
        if let minimum = plist?["LSMinimumSystemVersion"] as? String {
            let os = ProcessInfo.processInfo.operatingSystemVersion
            guard !Version.isNewer(minimum, than: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)") else {
                throw UpdateError(message: "新版本需要 macOS \(minimum) 或更高版本。")
            }
        }
        let root = app.resolvingSymlinksInPath().path + "/"
        if let enumerator = fm.enumerator(at: app, includingPropertiesForKeys: [.isSymbolicLinkKey]) {
            for case let file as URL in enumerator {
                if try file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true,
                   !file.resolvingSymlinksInPath().path.hasPrefix(root) {
                    throw UpdateError(message: "更新包包含越界链接，已停止安装。")
                }
            }
        }
        _ = try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
        let binary = try Data(contentsOf: app.appendingPathComponent("Contents/MacOS/NetSplit"), options: .mappedIfSafe)
        guard supportsCurrentArchitecture(binary) else { throw UpdateError(message: "更新包不支持当前 Mac 的处理器。") }
    }

    // 直接读取 Mach-O 头，用户机器无需安装 Xcode / lipo。
    static func supportsCurrentArchitecture(_ data: Data) -> Bool {
        #if arch(arm64)
        let expected: UInt32 = 0x0100000c
        #else
        let expected: UInt32 = 0x01000007
        #endif
        func word(_ offset: Int, little: Bool = false) -> UInt32 {
            guard offset >= 0, offset + 4 <= data.count else { return 0 }
            let bytes = Array(data[offset..<(offset + 4)])
            return (little ? Array(bytes.reversed()) : bytes).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        }
        switch word(0) {
        case 0xcffaedfe: return word(4, little: true) == expected
        case 0xfeedfacf: return word(4) == expected
        case 0xcafebabe, 0xcafebabf, 0xbebafeca, 0xbfbafeca:
            let magic = word(0)
            let little = magic == 0xbebafeca || magic == 0xbfbafeca
            let count = Int(word(4, little: little))
            let stride = magic == 0xcafebabf || magic == 0xbfbafeca ? 32 : 20
            guard count > 0, count <= 32, 8 + count * stride <= data.count else { return false }
            return (0..<count).contains { word(8 + $0 * stride, little: little) == expected }
        default: return false
        }
    }

    static func validateChecksum(_ file: URL, expected: String) throws {
        let digest = SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
        guard digest == expected.lowercased() else { throw UpdateError(message: "更新包校验失败，请重新下载。") }
    }

    private static func download(_ asset: ReleaseAsset) async throws -> URL {
        var request = URLRequest(url: asset.browser_download_url)
        request.timeoutInterval = 120
        request.setValue("NetSplit-Updater", forHTTPHeaderField: "User-Agent")
        let (file, response) = try await URLSession.shared.download(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.scheme == "https",
              (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) == asset.size else {
            try? fm.removeItem(at: file)
            throw UpdateError(message: "更新下载失败或文件不完整，请重试。")
        }
        return file
    }

    static func prepare(_ release: ReleaseInfo, target: URL = Bundle.main.bundleURL,
                        progress: @escaping @Sendable (String) async -> Void) async throws -> PreparedUpdate {
        guard target.pathExtension == "app", target.standardizedFileURL.path == target.resolvingSymlinksInPath().path,
              Bundle(url: target)?.bundleIdentifier == bundleID else {
            throw UpdateError(message: "请从已安装的网卡分流应用中更新。")
        }
        let parent = target.deletingLastPathComponent()
        guard fm.isWritableFile(atPath: parent.path),
              !target.path.hasPrefix("/Volumes/"), !target.path.contains("/AppTranslocation/") else {
            throw UpdateError(message: "当前安装位置不可写。请先将应用移到有写入权限的应用程序目录，再点击更新。")
        }
        let peers = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && $0.bundleURL?.resolvingSymlinksInPath() == target }
        guard peers.isEmpty else { throw UpdateError(message: "同一安装位置还有其他实例，请退出其他实例后重试。") }
        let identity = try run("/usr/bin/stat", ["-f", "%d:%i:%m", target.path])
        let directory = parent.appendingPathComponent(".netsplit-update-\(UUID().uuidString)")
        try fm.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let prepared = PreparedUpdate(directory: directory, target: target, originalIdentity: identity)
        do {
            await progress("正在下载更新…")
            let manifestFile = try await download(release.manifest)
            defer { try? fm.removeItem(at: manifestFile) }
            let manifest = try JSONDecoder().decode(UpdateManifest.self, from: Data(contentsOf: manifestFile))
            try manifest.validate(for: release)
            let archive = try await download(release.archive)
            defer { try? fm.removeItem(at: archive) }
            try Task.checkCancellation()
            await progress("正在校验安装包…")
            try await Task.detached(priority: .userInitiated) {
                try validateChecksum(archive, expected: manifest.sha256)
                try validateArchiveEntries(run("/usr/bin/unzip", ["-Z1", archive.path]))
                // bsdtar 默认拒绝通过已有符号链接和 .. 向解压目录外写入。
                _ = try run("/usr/bin/tar", ["-xf", archive.path, "-C", directory.path])
                try validateBundle(prepared.candidate, version: release.version)
            }.value
            try Task.checkCancellation()
            return prepared
        } catch {
            prepared.discard()
            throw error
        }
    }

    /// 启动独立安装脚本；脚本确认父进程退出后才替换应用。
    static func handOff(_ update: PreparedUpdate) throws {
        guard let script = Bundle.main.url(forResource: "install-update", withExtension: "sh") else {
            throw UpdateError(message: "缺少更新组件，请重新安装完整应用。")
        }
        let helper = update.directory.appendingPathComponent("install-update.sh")
        try fm.copyItem(at: script, to: helper)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [helper.path, update.target.path, update.originalIdentity, String(ProcessInfo.processInfo.processIdentifier)]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        let deadline = Date().addingTimeInterval(5)
        while process.isRunning, Date() < deadline {
            if fm.fileExists(atPath: update.directory.appendingPathComponent("ready").path) { return }
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning { process.terminate(); process.waitUntilExit() }
        let reason = (try? String(contentsOf: update.directory.appendingPathComponent("failure"), encoding: .utf8))
            ?? "更新安装程序未能启动，请重试。"
        throw UpdateError(message: reason)
    }

    static func finishPreviousUpdate() {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "--netsplit-update-finish"), args.indices.contains(index + 1) else { return }
        let directory = URL(fileURLWithPath: args[index + 1]).standardizedFileURL
        let target = Bundle.main.bundleURL.resolvingSymlinksInPath()
        guard directory.path == directory.resolvingSymlinksInPath().path,
              directory.deletingLastPathComponent().path == target.deletingLastPathComponent().path,
              directory.lastPathComponent.hasPrefix(".netsplit-update-"),
              UUID(uuidString: String(directory.lastPathComponent.dropFirst(".netsplit-update-".count))) != nil,
              (try? String(contentsOf: directory.appendingPathComponent("target-path.txt"), encoding: .utf8)) == target.path + "\n" else { return }
        try? fm.removeItem(at: directory)
    }
}
