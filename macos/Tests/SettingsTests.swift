import Foundation

@main
enum SettingsTests {
    static func main() throws {
        let legacy = Data(#"{"proxyHost":"proxy.example","proxyPort":7890,"probeHost":"git.example","ethernetService":"USB LAN","wifiService":"Wi-Fi"}"#.utf8)
        let settings = try JSONDecoder().decode(SplitSettings.self, from: legacy)
        precondition(settings.showInMenuBar && settings.hideDockWhenClosed)
        precondition(settings.proxyHost == "proxy.example" && settings.proxyPort == 7890)
        precondition(settings.probeHost == "git.example" && settings.ethernetService == "USB LAN" && settings.wifiService == "Wi-Fi")
        precondition(SplitSettings.default.showInMenuBar && SplitSettings.default.hideDockWhenClosed)

        for menuBar in [true, false] {
            for hideDock in [true, false] {
                var next = settings
                next.showInMenuBar = menuBar
                next.hideDockWhenClosed = hideDock
                let data = try JSONEncoder().encode(next.normalized())
                let decoded = try JSONDecoder().decode(SplitSettings.self, from: data)
                precondition(decoded == next)
            }
        }
        print("Settings migration and all 4 display preference combinations passed")
    }
}
