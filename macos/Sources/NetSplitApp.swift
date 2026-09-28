import AppKit
import Combine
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
            .background(MainWindowReader { window in
                delegate.configure(model: model, window: window)
            })
        }
        .defaultSize(width: 420, height: 480)
    }
}

@MainActor
final class NetSplitDelegate: NSObject, NSApplicationDelegate {
    weak var model: SplitModel?
    private var mainWindow: NSWindow?
    private var mainWindowClosed = false
    private var settingsSubscription: AnyCancellable?
    private var snapshotSubscription: AnyCancellable?
    private var statusItem: NSStatusItem?
    private var displaySettings = SplitSettings.default
    private var finishedUpdateCleanup = false

    func configure(model: SplitModel, window: NSWindow) {
        self.model = model
        if !finishedUpdateCleanup {
            finishedUpdateCleanup = true
            UpdateInstaller.finishPreviousUpdate()
        }
        if mainWindow !== window {
            NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: mainWindow)
            NotificationCenter.default.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: mainWindow)
            mainWindow = window
            mainWindowClosed = false
            window.isReleasedWhenClosed = false
            NotificationCenter.default.addObserver(self, selector: #selector(windowWillClose(_:)), name: NSWindow.willCloseNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(windowDidBecomeKey(_:)), name: NSWindow.didBecomeKeyNotification, object: window)
        }
        if settingsSubscription == nil {
            settingsSubscription = model.$settings.sink { [weak self] settings in
                self?.applyDisplaySettings(settings)
            }
        }
        if snapshotSubscription == nil {
            snapshotSubscription = model.$snapshot
                .map(\.mode)
                .removeDuplicates()
                // @Published 在赋值前发布；切到下一次主线程调度后读取最新状态。
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.updateStatusIcon() }
        }
    }

    private func applyDisplaySettings(_ settings: SplitSettings) {
        displaySettings = settings
        if settings.showInMenuBar, statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            let menu = NSMenu()
            let open = menu.addItem(withTitle: "打开网络分流", action: #selector(openMainWindow), keyEquivalent: "")
            open.target = self
            menu.addItem(.separator())
            let quit = menu.addItem(withTitle: "退出", action: #selector(quitApplication), keyEquivalent: "")
            quit.target = self
            item.menu = menu
            statusItem = item
        } else if !settings.showInMenuBar, let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
        updateStatusIcon()
        updateDockVisibility()
    }

    private func updateStatusIcon() {
        guard let model, let button = statusItem?.button else { return }
        let title = "网络分流 · \(model.modeTitle)"
        button.image = NSImage(systemSymbolName: model.menuSymbol, accessibilityDescription: title)
        button.image?.isTemplate = true
        button.toolTip = title
    }

    private func updateDockVisibility() {
        let policy: NSApplication.ActivationPolicy = mainWindowClosed && displaySettings.hideDockWhenClosed
            ? .accessory : .regular
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
    }

    @objc private func windowWillClose(_ notification: Notification) {
        mainWindowClosed = true
        // 等窗口完成关闭再切换策略；若期间已重开，以最新状态为准。
        Task { @MainActor in self.updateDockVisibility() }
    }

    @objc private func windowDidBecomeKey(_ notification: Notification) {
        mainWindowClosed = false
        updateDockVisibility()
    }

    @objc private func openMainWindow() {
        mainWindowClosed = false
        updateDockVisibility()
        if mainWindow?.isMiniaturized == true { mainWindow?.deminiaturize(nil) }
        mainWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        model?.refresh()
    }

    @objc private func quitApplication() { NSApp.terminate(nil) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // 首次场景尚未创建时，让 SwiftUI 完成窗口创建。
        guard mainWindow != nil else { return true }
        openMainWindow()
        return false
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model?.busy == true ? .terminateCancel : .terminateNow
    }
    // 关闭窗口后保留进程和 SplitModel，重新打开时继续显示已有快照。
    // 真正退出仍由「退出」按钮或 Cmd-Q 触发。
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

/// 获取此场景自己的窗口，不依赖 NSApp.windows 的顺序或覆盖 SwiftUI 的窗口代理。
private struct MainWindowReader: NSViewRepresentable {
    var onResolve: (NSWindow) -> Void

    func makeNSView(context: Context) -> WindowView {
        let view = WindowView()
        view.onResolve = onResolve
        return view
    }

    func updateNSView(_ nsView: WindowView, context: Context) {
        nsView.onResolve = onResolve
    }

    final class WindowView: NSView {
        var onResolve: ((NSWindow) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { onResolve?(window) }
        }
    }
}
