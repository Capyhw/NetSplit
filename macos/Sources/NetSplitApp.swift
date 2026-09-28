import AppKit
import SwiftUI

@main
enum NetSplitEntry {
    @MainActor static func main() {
        if let result = ToolboxLifecycle.handleArguments() { exit(result) }
        NetSplitApp.main()
    }
}

struct NetSplitApp: App {
    @NSApplicationDelegateAdaptor(NetSplitDelegate.self) private var delegate
    @StateObject private var model = SplitModel()

    var body: some Scene {
        Window("网络分流", id: "main") {
            ScrollView {
                MenuPanel().environmentObject(model)
            }
            .frame(minWidth: 380, minHeight: 420)
            .onAppear { delegate.model = model }
        }
        .defaultSize(width: 420, height: 480)
    }
}

@MainActor
final class NetSplitDelegate: NSObject, NSApplicationDelegate {
    weak var model: SplitModel?
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { sender.windows.first?.makeKeyAndOrderFront(nil) }
        sender.activate(ignoringOtherApps: true)
        return true
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model?.busy == true ? .terminateCancel : .terminateNow
    }
    // 关闭窗口后保留进程和 SplitModel，重新打开时继续显示已有快照。
    // 真正退出仍由「退出」按钮或 Cmd-Q 触发。
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
