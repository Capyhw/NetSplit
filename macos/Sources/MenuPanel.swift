import AppKit
import SwiftUI

struct MenuPanel: View {
    @EnvironmentObject private var model: SplitModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if model.showSettings {
                settingsCard
            } else {
                laneCard
                actions
                probes
            }
            if let error = model.errorMessage {
                errorBanner(error)
            }
            if let phase = model.updatePhase {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(phase).font(.system(size: 11))
                    Spacer(minLength: 0)
                    if !model.installingUpdate {
                        Button("取消", action: model.cancelUpdate).controlSize(.small)
                    }
                }
                .accessibilityElement(children: .contain)
            }
            footer
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            // 动画只圈住浮层自己：加在根视图上会把整棵子树拖进动画事务，
            // 面板那层毛玻璃会跟着重算。
            toast.animation(.easeInOut(duration: 0.18), value: model.updateMessage)
        }
        .onAppear { model.refresh() }
        .onReceive(Timer.publish(every: 5, on: .main, in: .common).autoconnect()) { _ in
            if !model.busy, !model.showSettings { model.refresh() }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: model.menuSymbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(modeColor)
                .frame(width: 32, height: 32)
                .background(modeColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(model.modeTitle)
                    .font(.system(size: 15, weight: .semibold))
                Text(model.modeSubtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button(action: {
                if model.showSettings {
                    model.cancelSettings()
                } else {
                    model.openSettings()
                }
            }) {
                Image(systemName: model.showSettings ? "xmark.circle.fill" : "gearshape")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(model.showSettings ? "关闭设置" : "设置")
            .disabled(model.updating)
        }
    }

    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("应用显示")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            Toggle("在菜单栏中显示", isOn: model.binding(\.showInMenuBar))
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.system(size: 12))
            Toggle("关闭窗口后隐藏 Dock 图标", isOn: model.binding(\.hideDockWhenClosed))
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.system(size: 12))
            Text("关闭后继续运行，可从菜单栏或重新打开应用恢复窗口。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider()

            Text("局域网代理")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                TextField("IP 或主机名", text: model.binding(\.proxyHost))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12).monospaced())
                Text(":")
                    .foregroundStyle(.secondary)
                TextField("端口", text: model.portTextBinding)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12).monospaced())
                    .frame(width: 64)
            }
            Text("留空则网线直连 GitLab，不经过局域网代理")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)

            Text("GitLab 域名")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            TextField("用于探测网线是否能访问", text: model.binding(\.probeHost))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12).monospaced())

            Text("网线直连域名")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            TextEditor(text: model.binding(\.ethernetHostsText))
            .font(.system(size: 12).monospaced())
            .frame(height: 58)
            .scrollContentBackground(.hidden)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 5))
            .overlay {
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(Color(nsColor: .separatorColor))
            }
            .overlay(alignment: .topLeading) {
                if model.draft.ethernetHostsText.isEmpty {
                    Text("intranet.example.com")
                        .font(.system(size: 12).monospaced())
                        .foregroundStyle(.placeholder)
                        .padding(.leading, 5)
                        .padding(.top, 3)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityLabel("网线直连域名")
            Text("每行一个具体域名。保存后回到主界面应用。")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)

            Text("网卡（一般不用改）")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            servicePicker("网线", selection: model.binding(\.ethernetService))
            servicePicker("Wi-Fi", selection: model.binding(\.wifiService))

            HStack {
                Button("恢复默认") {
                    model.draft = .default
                }
                .controlSize(.small)
                Button("从 gitconfig 读取") {
                    model.importGitProxy()
                }
                .controlSize(.small)
                Spacer()
                Button("保存") { model.saveSettings() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .disabled(model.updating)
    }

    private func servicePicker(_ title: String, selection: Binding<String>) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 11))
                .frame(width: 40, alignment: .leading)
            Picker("", selection: selection) {
                Text("自动识别").tag("")
                ForEach(model.snapshot.services.map(\.name), id: \.self) { name in
                    Text(name).tag(name)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .controlSize(.small)
        }
    }

    private var laneCard: some View {
        VStack(spacing: 0) {
            LaneRow(
                title: "Wi-Fi",
                symbol: "wifi",
                info: model.snapshot.wifi,
                badge: model.snapshot.mode == .split ? "默认上网" : nil,
                accent: Color(red: 0.18, green: 0.62, blue: 0.55),
                active: model.snapshot.defaultIface == model.snapshot.wifi?.device
            )
            Divider().opacity(0.5)
            LaneRow(
                title: "网线",
                symbol: "cable.connector",
                info: model.snapshot.ethernet,
                badge: model.settings.usesProxy ? "局域网代理" : "直连 GitLab",
                accent: Color(red: 0.22, green: 0.45, blue: 0.86),
                active: model.settings.usesProxy
                    ? model.snapshot.lanProxyIface == model.snapshot.ethernet?.device
                    : model.snapshot.gitlabViaEthernet
            )
        }
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var actions: some View {
        VStack(spacing: 8) {
            let canApply = !model.busy && model.snapshot.wifi?.ip != nil && model.snapshot.ethernet?.ip != nil
            Button(action: model.enableSplit) {
                labelButton(model.snapshot.mode == .split ? "应用分流配置" : "开启分流", systemImage: "wifi")
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(red: 0.18, green: 0.62, blue: 0.55))
            .controlSize(.large)
            .disabled(!canApply)

            if model.snapshot.mode == .split {
                Button(action: model.disableSplit) {
                    labelButton("恢复原有网络", systemImage: "cable.connector")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(model.busy)
            }

            Text("修改系统路由和网络服务顺序需要管理员授权")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var probes: some View {
        VStack(spacing: 6) {
            ProbeRow(
                title: "默认出口",
                value: defaultRouteText,
                ok: model.snapshot.defaultIface != nil
            )
            if model.settings.usesProxy {
                ProbeRow(
                    title: "局域网代理",
                    value: lanProxyText,
                    ok: model.snapshot.lanProxyReachable
                        && (model.snapshot.ethernet?.device == nil
                            || model.snapshot.lanProxyIface == model.snapshot.ethernet?.device)
                )
            }
            if !model.settings.probeHost.isEmpty {
                ProbeRow(
                    title: "网线访问 GitLab",
                    value: gitlabProbeText,
                    ok: model.snapshot.gitlabViaEthernet
                )
            }
        }
    }

    private var footer: some View {
        HStack {
            Toggle("登录时启动", isOn: launchAtLoginBinding)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))
                .disabled(model.updating)
            Spacer(minLength: 4)
            Button("刷新") { model.refresh() }
                .disabled(model.busy)
            updateButton
            Button("退出") { model.quit() }
                .disabled(model.updating)
        }
        .controlSize(.small)
        .font(.system(size: 11))
    }

    /// 「已是最新」这类一闪而过的反馈做成浮层：overlay 不参与布局
    /// （官方文档：基准视图决定最终布局尺寸），面板高度就不会因为多了一行字而变化。
    /// 浮层不吃点击，不会挡住底下的按钮。
    ///
    /// 底色用不透光的纯色，不用 material —— 面板窗口本身就是毛玻璃，
    /// 在里面再叠一层 material 会让整块面板的 backdrop 重算（看起来变透）。
    @ViewBuilder
    private var toast: some View {
        if let message = model.updateMessage {
            Text(message)
                .font(.system(size: 11))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
                .overlay(Capsule().strokeBorder(.quaternary, lineWidth: 0.5))
                .padding(.bottom, 6)
                .allowsHitTesting(false)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    @ViewBuilder
    private var updateButton: some View {
        if let update = model.availableUpdate {
            Button(action: model.installUpdate) {
                Label("更新到 v\(update.version)", systemImage: "arrow.down.circle")
            }
            .buttonStyle(.borderedProminent)
            .help("下载并安装更新，完成后自动重启。\n" + update.notes)
            .disabled(model.busy || model.checkingUpdate)
        } else {
            Button("检查更新") { model.checkForUpdates(manual: true) }
                .disabled(model.checkingUpdate || model.updating)
        }
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { model.launchAtLogin },
            set: { model.toggleLaunchAtLogin($0) }
        )
    }

    private var modeColor: Color {
        switch model.snapshot.mode {
        case .split: Color(red: 0.18, green: 0.62, blue: 0.55)
        case .ethernetFirst: Color(red: 0.22, green: 0.45, blue: 0.86)
        case .unknown: .secondary
        }
    }

    private var defaultRouteText: String {
        let iface = model.snapshot.defaultIface ?? "?"
        if iface == model.snapshot.wifi?.device { return "\(iface)  Wi-Fi" }
        if iface == model.snapshot.ethernet?.device { return "\(iface)  网线" }
        return iface
    }

    private var lanProxyText: String {
        let host = model.settings.proxyDisplay
        let via = model.snapshot.lanProxyIface ?? "?"
        if model.snapshot.lanProxyReachable {
            return "\(host)  \(via)"
        }
        return "\(host)  不通"
    }

    private var gitlabProbeText: String {
        guard let ip = model.snapshot.gitlabIP else { return "解析失败" }
        if model.snapshot.gitlabViaEthernet {
            return "\(ip)  通"
        }
        return "\(ip)  不通"
    }

    private func labelButton(_ title: String, systemImage: String) -> some View {
        HStack {
            if model.busy {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: systemImage)
            }
            Text(title)
        }
        .frame(maxWidth: .infinity)
    }

    private func errorBanner(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.red)
            .fixedSize(horizontal: false, vertical: true)
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct LaneRow: View {
    let title: String
    let symbol: String
    let info: InterfaceInfo?
    let badge: String?
    let accent: Color
    let active: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                    if let badge {
                        Text(badge)
                            .font(.system(size: 9, weight: .medium))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(accent.opacity(0.15), in: Capsule())
                            .foregroundStyle(accent)
                    }
                }
                Text(detail)
                    .font(.system(size: 10).monospaced())
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Circle()
                .fill(info?.ip == nil ? Color.secondary.opacity(0.35) : (active ? accent : Color.secondary.opacity(0.45)))
                .frame(width: 7, height: 7)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var detail: String {
        guard let info else { return "未连接" }
        let ip = info.ip ?? "无地址"
        return "\(info.device)  \(ip)"
    }
}

private struct ProbeRow: View {
    let title: String
    let value: String
    let ok: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(ok ? Color(red: 0.18, green: 0.62, blue: 0.55) : Color.orange)
                .font(.system(size: 11))
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .leading)
            Text(value)
                .font(.system(size: 11).monospaced())
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
    }
}
