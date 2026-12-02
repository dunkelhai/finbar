#if canImport(XCTest)
import XCTest
@testable import FinbarCore

final class HookInstallerTests: XCTestCase {
    let command = HookInstaller.command(port: 47823, token: "tok")

    func existingSettings() -> [String: Any] {
        [
            "model": "opus",
            "permissions": ["allow": ["Bash(ls)"]],
            "hooks": [
                "PreToolUse": [
                    ["matcher": "Bash", "hooks": [["type": "command", "command": "my-linter.sh"]]],
                ],
                "Stop": [
                    ["hooks": [["type": "command", "command": "say done"]]],
                ],
            ],
        ]
    }

    func testCommandShape() {
        XCTAssertTrue(command.hasPrefix("FINBAR_HOOK=1 curl -s -m 1"))
        XCTAssertTrue(command.contains("'X-Finbar-Token: tok'"))
        XCTAssertTrue(command.contains("http://127.0.0.1:47823/event"))
        XCTAssertTrue(command.hasSuffix("|| true"))
        XCTAssertFalse(HookInstaller.command(port: 1, token: nil).contains("X-Finbar-Token"))
    }

    func testInstallKeepsUserHooksAndSettings() throws {
        let result = try HookInstaller.install(into: existingSettings(), command: command)
        XCTAssertEqual(Set(result.added), Set(HookInstaller.events))
        let settings = result.settings
        XCTAssertEqual(settings["model"] as? String, "opus")
        let hooks = try XCTUnwrap(settings["hooks"] as? [String: Any])
        let pre = try XCTUnwrap(hooks["PreToolUse"] as? [[String: Any]])
        XCTAssertEqual(pre.count, 2)
        XCTAssertEqual((pre[0]["hooks"] as? [[String: Any]])?.first?["command"] as? String, "my-linter.sh")
        XCTAssertEqual(pre[1]["matcher"] as? String, "*")
        let stop = try XCTUnwrap(hooks["Stop"] as? [[String: Any]])
        XCTAssertEqual(stop.count, 2)
        XCTAssertNil(stop[1]["matcher"])
    }

    func testInstallIsIdempotentAndUpdatesCommand() throws {
        let first = try HookInstaller.install(into: [:], command: command)
        let second = try HookInstaller.install(into: first.settings, command: command)
        XCTAssertFalse(second.changed)
        let newCommand = HookInstaller.command(port: 50000, token: "other")
        let third = try HookInstaller.install(into: first.settings, command: newCommand)
        XCTAssertTrue(third.added.isEmpty)
        XCTAssertEqual(Set(third.updated), Set(HookInstaller.events))
        let hooks = third.settings["hooks"] as! [String: Any]
        let groups = hooks["Stop"] as! [[String: Any]]
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual((groups[0]["hooks"] as! [[String: Any]])[0]["command"] as? String, newCommand)
    }

    func testUninstallRemovesOnlyFinbar() throws {
        let installed = try HookInstaller.install(into: existingSettings(), command: command).settings
        let (settings, removed) = HookInstaller.uninstall(from: installed)
        XCTAssertEqual(removed, HookInstaller.events.count)
        XCTAssertTrue(NSDictionary(dictionary: settings).isEqual(to: existingSettings()))
        XCTAssertEqual(HookInstaller.uninstall(from: settings).removed, 0)
    }

    func testUninstallFromEmptyRemovesHooksKey() throws {
        let installed = try HookInstaller.install(into: ["theme": "dark"], command: command).settings
        let (settings, _) = HookInstaller.uninstall(from: installed)
        XCTAssertNil(settings["hooks"])
        XCTAssertEqual(settings["theme"] as? String, "dark")
    }

    func testRefusesUnexpectedShapes() {
        XCTAssertThrowsError(try HookInstaller.install(into: ["hooks": "nope"], command: command))
        XCTAssertThrowsError(try HookInstaller.install(into: ["hooks": ["Stop": "nope"]], command: command))
    }

    func testStatus() throws {
        let installed = try HookInstaller.install(into: existingSettings(), command: command, events: ["Stop"]).settings
        XCTAssertEqual(HookInstaller.installedEvents(in: installed), ["Stop"])
    }

    func testSettingsFileBackupAndRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("finbar-hooks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = JSONSettingsFile(url: dir.appendingPathComponent("settings.json"))
        XCTAssertEqual(try file.read().count, 0)
        XCTAssertNil(try file.write(["a": 1]))
        let backup = try XCTUnwrap(try file.write(["a": 2]))
        XCTAssertEqual(try JSONSettingsFile(url: backup).read()["a"] as? Int, 1)
        XCTAssertEqual(try file.read()["a"] as? Int, 2)

        try Data("{ not json".utf8).write(to: file.url)
        XCTAssertThrowsError(try file.read())
        try Data("[1,2]".utf8).write(to: file.url)
        XCTAssertThrowsError(try file.read())
    }
}
#endif
