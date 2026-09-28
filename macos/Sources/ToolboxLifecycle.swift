import AppKit
import Foundation
import ServiceManagement

/// 由拾用调用的固定生命周期协议，不接受任意命令或路径。
enum ToolboxLifecycle {
    @MainActor static func handleArguments() -> Int32? {
        let args = CommandLine.arguments
        if args.contains("--shiyong-protocol") { print("1"); return 0 }
        let canOpen = args.contains("--shiyong-can-open")
        let uninstall = args.contains("--shiyong-uninstall")
        guard canOpen || uninstall || args.contains("--shiyong-prepare-update") else { return nil }
        do {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: "com.weiyuhang.netsplit")
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            for app in others {
                guard app.bundleURL?.resolvingSymlinksInPath() == Bundle.main.bundleURL.resolvingSymlinksInPath() else {
                    throw SplitError.privileged("另一个位置的 NetSplit 正在运行，请先退出它后重试")
                }
                if canOpen { continue }
                guard app.terminate() else { throw SplitError.privileged("请等待网络操作完成，并关闭网络分流窗口后重试") }
            }
            if canOpen { print("ok"); return 0 }
            let deadline = Date().addingTimeInterval(8)
            while others.contains(where: { !$0.isTerminated }), Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            }
            guard others.allSatisfy({ $0.isTerminated }) else {
                throw SplitError.privileged("网络分流仍在运行，应用已保留")
            }
            if uninstall {
                try SplitEngine.restoreManagedChanges()
                if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                    try SMAppService.mainApp.unregister()
                }
            }
            print("ok")
            return 0
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            return 1
        }
    }
}
