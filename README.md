# NetSplit

macOS 独立窗口工具：同时连着 **Wi-Fi 和网线** 时，把默认上网切到 Wi-Fi，内网 / GitLab 留在网线。

A macOS menu bar app that splits traffic across two interfaces: Wi-Fi for the default internet path, Ethernet for LAN or GitLab.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue) ![arm64](https://img.shields.io/badge/arch-arm64-lightgrey) ![license](https://img.shields.io/badge/license-MIT-green)

## 它做什么

插上网线时，macOS 默认几乎所有流量都走网线。NetSplit 可以调整**网络服务顺序**，并为配置的域名添加有线 IPv4 主机路由：

- **开启分流**：Wi-Fi 作为默认出口
- **网线**：继续承担局域网，并直连指定域名
- **恢复**：还原原有服务顺序，移除 NetSplit 添加的主机路由

不是 VPN，也不接管全部数据包。Clash **TUN 模式**会抢走默认路由，这时应以 Clash 规则为准（见下方说明）。

## 安装

### 窗口 App

```bash
cd macos
./build.sh install    # 编译并拷到 /Applications
# 或
./build.sh dmg        # 生成可分发的 DMG
./build.sh pkg        # 生成 pkg 安装包
```

依赖：Xcode Command Line Tools（`swiftc`、`iconutil`）。目前只编 **Apple Silicon**。

打开后显示普通窗口，默认同时显示菜单栏图标。关闭窗口后应用继续运行并隐藏 Dock 图标，可从菜单栏或重新打开应用恢复窗口和已有状态；点击「退出」或按 Cmd-Q 才会退出应用。两项显示行为均可在设置中关闭，保存后生效。切换服务顺序需要输入本机密码。

也可从 [Releases](https://github.com/Capyhw/NetSplit/releases) 下载 `.dmg` / `.pkg`。未做 Apple 公证，第一次打开请右键 → 打开。

## 发布 Release

版本号在 `macos/Info.plist` 的 `CFBundleShortVersionString`。打 tag 并推送后，GitHub Actions 会编译并创建 Release：

```bash
# 1. 改 Info.plist 版本，提交
# 2. 打 tag（与版本号一致）
git tag v0.3.0
git push origin v0.3.0
```

在仓库页面也可以：右侧 **Releases → Draft a new release → Choose a tag → 填标题 → Publish**。若已配置 Actions，推送 `v*` tag 会自动挂上安装包。

本地手动发布：

```bash
./macos/build.sh dist
gh release create v0.3.0 macos/build/*.dmg macos/build/*.pkg --generate-notes
```

## 设置

齿轮里可配：

| 项 | 含义 |
|---|---|
| 在菜单栏中显示 | 默认开启；菜单栏提供打开窗口、退出入口 |
| 关闭窗口后隐藏 Dock 图标 | 默认开启；重新打开窗口时恢复 Dock 图标，最小化不隐藏 |
| 局域网代理 | 例如另一台电脑上的 Clash/HTTP 代理。**留空** = 不走代理，GitLab 走网线直连 |
| GitLab 域名 | 用来探测网线能否访问（绑定网线网卡测 80/443） |
| 网线直连域名 | 每行一个具体域名，配置局域网代理时也可同时使用 |
| 网卡 | 一般自动识别；USB 网卡名字特殊时再手选 |
| 从 gitconfig 读取 | 导入全局 `http.proxy` / `http.<url>.proxy` |

配置文件：`~/.config/net-split/config.json`

```json
{
  "proxyHost": "",
  "proxyPort": 0,
  "probeHost": "",
  "ethernetHosts": [],
  "ethernetService": "",
  "wifiService": "",
  "showInMenuBar": true,
  "hideDockWhenClosed": true
}
```

修改网线直连域名后先保存，再从主界面点击「开启分流」或「应用分流配置」。应用时会重新解析各域名的 IPv4，并更新 NetSplit 自己添加的主机路由。

## 应用内更新

发现新版本后，点击「更新到 v…」即可在应用内下载、校验并安装，完成后自动重启，无需打开网页手动下载安装包。下载和校验期间可以取消，失败后可重试。

更新复用 GitHub Release 的 ZIP 和 SHA-256 清单，并校验应用标识、版本、处理器架构及代码签名完整性。独立安装和拾用安装均在原位置替换应用，保留配置和登录启动设置。安装时先保留原应用备份，替换或启动命令失败会尝试恢复；新版成功创建窗口后才清理备份。若新版启动异常，备份保留在应用旁的隐藏 `.netsplit-update-*` 目录中。

当前安装目录必须可写；从 DMG、系统隔离目录或无写入权限的位置运行时，会提示先移动应用，不会直接替换。已发布的旧版仍需通过拾用或手动安装一次带有此功能的版本，此后的升级即可在应用内完成。

## Clash TUN

NetSplit 改的是系统服务顺序。Clash / mihomo **TUN** 会再插 `utun` 并接管默认路由，普通上网不再跟服务顺序走。

- 继续用 NetSplit：关掉 Clash TUN，只用系统代理
- 必须开 TUN：在 Clash 里用 `type: direct` + `interface-name` 把内网绑到网线，并排除局域网网段

## 开发

```
macos/
  Sources/                # SwiftUI 普通窗口
  Resources/icon-1024.png
  build.sh                # build | open | install | pkg | dmg | dist
  packaging/              # pkg 脚本、SetIcon
```

需要管理员权限的操作通过 `osascript` 的 `do shell script … with administrator privileges` 执行。

## License

MIT


## 拾用集成（0.5.0）

NetSplit 保持独立开发和发布，可以独立安装，也可由拾用应用中心下载安装。

```sh
./macos/build.sh toolbox  # ZIP + SHA-256 清单
./macos/build.sh dist     # DMG、PKG、ZIP 和清单
bash macos/test.sh        # 临时目录恢复测试，不修改网络
```

CI 固定 Apple Silicon，校验 tag 与 Info.plist 版本一致，并上传 ZIP 与 `shiyong-macos-arm64.json`。发布新 Release 后拾用才能一键安装；本地改动不改变已发布的旧包。

拾用安装到自己的用户数据目录，不覆盖 `/Applications/网卡分流.app`。关闭窗口或退出不会恢复网络；从拾用卸载会退出实例、恢复已记录的网络修改并撤销登录启动，失败则保留应用。个人设置保留。

固定 CLI 协议：`--shiyong-protocol`（只读版本）、`--shiyong-prepare-update`（退出实例）、`--shiyong-uninstall`（恢复网络后准备卸载）。不接受任意命令或路径。

恢复不再忽略命令错误，修改前先保存记录。记录损坏、路由被其他程序改动、授权取消或校验失败时停止卸载。无记录不调整网络。新记录使用 JSON，兼容读旧格式，不建议用旧版应用读取新格式记录。
