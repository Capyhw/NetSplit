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
        precondition(settings.ethernetHosts.isEmpty && SplitSettings.default.ethernetHosts.isEmpty)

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
        var domains = settings
        domains.ethernetHostsText = " Intranet.Example.com\n\nwiki.example.com\r\nintranet.example.com  "
        let normalized = domains.normalized()
        precondition(normalized.ethernetHosts == ["intranet.example.com", "wiki.example.com"])
        precondition(normalized.invalidEthernetHost == nil)
        let saved = try JSONEncoder().encode(normalized)
        let restored = try JSONDecoder().decode(SplitSettings.self, from: saved)
        precondition(restored == normalized)
        domains.ethernetHostsText = "wiki.example.com\n*.example.com"
        precondition(domains.normalized().invalidEthernetHost == "*.example.com")
        domains.ethernetHostsText = "http://wiki.example.com/"
        precondition(domains.normalized().invalidEthernetHost == "http://wiki.example.com/")
        print("Settings migration, display preferences and Ethernet host list passed")
    }
}
