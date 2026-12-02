import AppKit
import Foundation
import ServiceManagement
import SwiftUI

@MainActor
final class SplitModel: ObservableObject {
    @Published var snapshot = NetworkSnapshot.empty
    @Published var settings = SplitSettings.load()
    @Published var draft = SplitSettings.load()
    @Published var showSettings = false
    @Published var busy = false
    @Published var errorMessage: String?
    @Published var launchAtLogin = false
    @Published var lastRefresh: Date?
    @Published var checkingUpdate = false
    @Published var availableUpdate: ReleaseInfo?
    @Published var updateMessage: String?
    @Published var updatePhase: String?
    @Published var installingUpdate = false
    var updating: Bool { updatePhase != nil }
    private var updateTask: Task<Void, Never>?

    private var updateMessageToken = 0

    var menuSymbol: String {
        switch snapshot.mode {
        case .split: "wifi"
        case .ethernetFirst: "cable.connector"
        case .unknown: "network"
        }
    }

    var modeTitle: String {
        switch snapshot.mode {
        case .split: "分流中"
        case .ethernetFirst: "网线优先"
        case .unknown: "未识别"
        }
    }

    var modeSubtitle: String {
        switch snapshot.mode {
        case .split: "Wi-Fi 为默认出口"
        case .ethernetFirst: "默认全部走网线"
        case .unknown: "插上网线并连上 Wi-Fi 后再看"
        }
    }

    init() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
        refresh()
        checkForUpdates(manual: false)
    }

    func refresh() {
        Task { await refreshNow() }
    }

    func refreshNow() async {
        let current = settings
        let snap = await Task.detached(priority: .userInitiated) {
            SplitEngine.snapshot(current)
        }.value
        snapshot = snap
        lastRefresh = Date()
    }

    func enableSplit() {
        let current = settings
        runChange { try SplitEngine.enableSplit(current) }
    }

    func disableSplit() {
        let current = settings
        runChange { try SplitEngine.disableSplit(current) }
    }

    func openSettings() {
        draft = settings
        showSettings = true
    }

    func cancelSettings() {
        draft = settings
        showSettings = false
    }

    func importGitProxy() {
        errorMessage = nil
        do {
            let imported = try SplitEngine.readGitProxy()
            var next = draft
            next.proxyHost = imported.proxyHost
            next.proxyPort = imported.proxyPort
            if let probe = imported.probeHost, !probe.isEmpty {
                next.probeHost = probe
            }
            draft = next
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func saveSettings() {
        let next = draft.normalized()
        if next.usesProxy, next.proxyPort < 1 {
            errorMessage = "填写了代理地址时，请同时填写端口"
            return
        }
        if let host = next.invalidEthernetHost {
            errorMessage = SplitError.invalidHost(host).localizedDescription
            return
        }
        do {
            try next.save()
        } catch {
            errorMessage = "保存设置失败：\(error.localizedDescription)"
            return
        }
        settings = next
        showSettings = false
        errorMessage = nil
        refresh()
    }

    func binding<Value>(_ keyPath: WritableKeyPath<SplitSettings, Value>) -> Binding<Value> {
        Binding(
            get: { self.draft[keyPath: keyPath] },
            set: { value in
                var next = self.draft
                next[keyPath: keyPath] = value
                self.draft = next
            }
        )
    }

    var portTextBinding: Binding<String> {
        Binding(
            get: { self.draft.proxyPort > 0 ? String(self.draft.proxyPort) : "" },
            set: { text in
                var next = self.draft
                let digits = text.filter(\.isNumber)
                next.proxyPort = digits.isEmpty ? 0 : (Int(digits) ?? 0)
                self.draft = next
            }
        )
    }

    func toggleLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = SMAppService.mainApp.status == .enabled
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            errorMessage = "登录启动失败。把 App 放到「应用程序」后再试。\n\(error.localizedDescription)"
        }
    }

    func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - 检查更新

    /// 启动时静默查一次；手动检查才回写 updateMessage。
    func checkForUpdates(manual: Bool) {
        guard !checkingUpdate, !updating else { return }
        checkingUpdate = true
        Task {
            let result = await UpdateChecker.latestRelease()
            checkingUpdate = false
            switch result {
            case .available(let info):
                availableUpdate = info
            case .upToDate:
                availableUpdate = nil
                if manual { showUpdateMessage("已是最新") }
            case .failed:
                if manual { showUpdateMessage("检查更新失败") }
            }
        }
    }

    func installUpdate() {
        guard let info = availableUpdate, !busy, !checkingUpdate else { return }
        busy = true
        errorMessage = nil
        updatePhase = "正在准备更新…"
        updateTask = Task {
            var prepared: PreparedUpdate?
            do {
                let ready = try await UpdateInstaller.prepare(info) { phase in
                    await MainActor.run { self.updatePhase = phase }
                }
                prepared = ready
                try Task.checkCancellation()
                installingUpdate = true
                updatePhase = "正在安装，即将重启…"
                try await Task.detached { try UpdateInstaller.handOff(ready) }.value
                // 独立安装程序已就绪，允许这一次正常退出。
                busy = false
                NSApp.terminate(nil)
            } catch {
                prepared?.discard()
                if !Task.isCancelled { errorMessage = "更新失败：\(error.localizedDescription)" }
                updatePhase = nil
                installingUpdate = false
                busy = false
                updateTask = nil
            }
        }
    }

    func cancelUpdate() {
        guard !installingUpdate else { return }
        updateTask?.cancel()
    }

    /// 3 秒后自动清空，用递增令牌保证只清掉自己写的那条。
    private func showUpdateMessage(_ text: String) {
        updateMessage = text
        updateMessageToken += 1
        let token = updateMessageToken
        Task {
            try? await Task.sleep(for: .seconds(3))
            if updateMessageToken == token { updateMessage = nil }
        }
    }

    private func runChange(_ work: @escaping () throws -> Void) {
        guard !busy else { return }
        busy = true
        errorMessage = nil
        Task { @MainActor in
            do {
                try work()
                await refreshNow()
            } catch {
                errorMessage = error.localizedDescription
                await refreshNow()
            }
            busy = false
        }
    }
}
