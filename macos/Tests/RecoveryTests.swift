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
        try "corrupt".write(to: SplitEngine.stateFile, atomically: true, encoding: .utf8)
        do { try SplitEngine.restoreManagedChanges(); fatalError("Corrupt state must fail closed") }
        catch { precondition(FileManager.default.fileExists(atPath: SplitEngine.stateFile.path)) }
        let lock = try NetworkChangeLock()
        do { _ = try NetworkChangeLock(); fatalError("Concurrent operation must be rejected") }
        catch { }
        lock.unlock()
        print("5 recovery checks passed; no network changes or administrator prompts")
    }
}
