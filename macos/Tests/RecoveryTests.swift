import Foundation

@main
enum RecoveryTests {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        setenv("XDG_CACHE_HOME", root.path, 1)
        defer { try? FileManager.default.removeItem(at: root) }
        // No saved changes: do not require network discovery or administrator authorization.
        try SplitEngine.restoreManagedChanges()
        precondition(!FileManager.default.fileExists(atPath: SplitEngine.stateFile.path))
        try SplitEngine.saveState(mode: "off", previousOrder: ["Wi-Fi", "LAN, USB"], ethernetGateway: "")
        precondition(SplitEngine.loadState()?.previousOrder == ["Wi-Fi", "LAN, USB"])
        try SplitEngine.restoreManagedChanges()
        // Legacy v0.4 records are still understood.
        try "MODE=off\nPREV_ORDER=Wi-Fi,Ethernet\nETH_GW=\nGITLAB_IPS=\n".write(to: SplitEngine.stateFile, atomically: true, encoding: .utf8)
        precondition(SplitEngine.loadState()?.previousOrder == ["Wi-Fi", "Ethernet"])
        try SplitEngine.restoreManagedChanges()
        try "MODE=split\nPREV_ORDER=Wi-Fi,Ethernet\nETH_GW=192.0.2.1\nGITLAB_IPS=198.51.100.7\n".write(to: SplitEngine.stateFile, atomically: true, encoding: .utf8)
        precondition(SplitEngine.loadState()?.managedHostIPs == ["198.51.100.7"])
        try SplitEngine.saveState(mode: "split", previousOrder: ["Wi-Fi", "Ethernet"], ethernetGateway: "192.0.2.1", managedHostIPs: ["198.51.100.7"])
        let state = try Data(contentsOf: SplitEngine.stateFile)
        let oldFormat = try JSONSerialization.jsonObject(with: state) as? [String: Any]
        precondition(oldFormat?["gitlabIPs"] as? [String] == ["198.51.100.7"])
        precondition(SplitEngine.loadState()?.managedHostIPs == ["198.51.100.7"])
        try "corrupt".write(to: SplitEngine.stateFile, atomically: true, encoding: .utf8)
        do { try SplitEngine.restoreManagedChanges(); fatalError("Corrupt state must fail closed") }
        catch { precondition(FileManager.default.fileExists(atPath: SplitEngine.stateFile.path)) }
        let lock = try NetworkChangeLock()
        do { _ = try NetworkChangeLock(); fatalError("Concurrent operation must be rejected") }
        catch { }
        lock.unlock()
        try checkHostResolution()
        try checkHostRouteChanges()
        print("Recovery and Ethernet host routing checks passed; no network changes or administrator prompts")
    }

    static func checkHostResolution() throws {
        var settings = SplitSettings.default
        settings.proxyHost = "proxy.example.com"
        settings.probeHost = "git.example.com"
        settings.ethernetHosts = ["intranet.example.com", "wiki.example.com"]
        let addresses = [
            "intranet.example.com": ["198.51.100.7", "198.51.100.8"],
            "wiki.example.com": ["198.51.100.8"],
            "git.example.com": ["198.51.100.9"]
        ]
        let withProxy = try SplitEngine.desiredHostIPs(settings) { addresses[$0, default: []] }
        precondition(withProxy == ["198.51.100.7", "198.51.100.8"])
        settings.proxyHost = ""
        let withoutProxy = try SplitEngine.desiredHostIPs(settings) { addresses[$0, default: []] }
        precondition(withoutProxy == ["198.51.100.7", "198.51.100.8", "198.51.100.9"])
        settings.ethernetHosts.append("missing.example.com")
        do {
            _ = try SplitEngine.desiredHostIPs(settings) { addresses[$0, default: []] }
            fatalError("Unresolved Ethernet domains must fail before any routing changes")
        } catch SplitError.unresolvedHost(let host) {
            precondition(host == "missing.example.com")
        }
    }

    static func checkHostRouteChanges() throws {
        let gateway = "192.0.2.1"
        let cachedIP = "198.51.100.7"
        let keptIP = "198.51.100.8"
        let removedIP = "198.51.100.9"
        let externalIP = "198.51.100.10"
        let onLinkIP = "192.0.2.42"
        let changedIP = "198.51.100.11"
        let cached = SplitEngine.RouteLookup(output: """
            destination: \(cachedIP)
                gateway: 203.0.113.1
              interface: en0
                  flags: <UP,GATEWAY,HOST,DONE,WASCLONED,IFSCOPE,IFREF,GLOBAL>
            """)
        precondition(cached?.interface == "en0" && cached?.isExplicitHost(cachedIP) == false)
        let onLink = SplitEngine.RouteLookup(output: """
            destination: \(onLinkIP)
              interface: en7
                  flags: <UP,HOST,DONE,LLINFO,WASCLONED,IFSCOPE,IFREF>
            """)
        let routes = [cachedIP: cached, onLinkIP: onLink, keptIP: route(keptIP, gateway: gateway),
                      externalIP: route(externalIP, gateway: gateway), removedIP: route(removedIP, gateway: gateway),
                      changedIP: route(changedIP, gateway: "203.0.113.1", interface: "en0")]

        let changes = try SplitEngine.hostRouteChanges(
            desired: [cachedIP, keptIP, externalIP, onLinkIP], managed: [keptIP, removedIP],
            device: "en7", gateway: gateway
        ) { routes[$0] ?? nil }
        precondition(changes.add == [cachedIP] && changes.remove == [removedIP])
        precondition(changes.managed == [cachedIP, keptIP])
        do {
            _ = try SplitEngine.hostRouteChanges(desired: [], managed: [changedIP], device: "en7", gateway: gateway) { routes[$0] ?? nil }
            fatalError("A route owned by another tool must be preserved")
        } catch SplitError.privileged { }
    }

    static func route(_ ip: String, gateway: String, interface: String = "en7") -> SplitEngine.RouteLookup? {
        SplitEngine.RouteLookup(output: """
            destination: \(ip)
                gateway: \(gateway)
              interface: \(interface)
                  flags: <UP,GATEWAY,HOST,DONE,STATIC>
            """)
    }
}
