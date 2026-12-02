import Foundation

public enum HookInstallerError: Error, CustomStringConvertible {
    case notAnObject(String)
    case unreadable(String)
    case tooLarge

    public var description: String {
        switch self {
        case .notAnObject(let what): return "\(what) is not a JSON object/array as expected; leaving the file untouched"
        case .unreadable(let reason): return "could not read settings: \(reason)"
        case .tooLarge: return "settings file is larger than 4 MB; leaving it untouched"
        }
    }
}

/// Adds and removes Finbar's entries in Claude Code's `settings.json`.
///
/// Finbar's hooks are recognized by the `FINBAR_HOOK=1` prefix of their command,
/// so nothing else in the file is ever changed or removed.
public enum HookInstaller {
    public static let marker = "FINBAR_HOOK=1"

    /// Hook events Finbar listens to. Tool events get the `"*"` matcher.
    public static let events = [
        "SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure",
        "PermissionRequest", "Notification", "Stop", "PreCompact", "SessionEnd",
    ]
    static let toolEvents: Set<String> = ["PreToolUse", "PostToolUse", "PostToolUseFailure", "PermissionRequest"]

    /// The shell command each hook runs: forwards the hook JSON (stdin) to Finbar.
    /// It is silent, gives up after 1 s and never fails, so Claude Code is never slowed down or blocked.
    public static func command(port: UInt16, token: String?) -> String {
        var parts = [
            marker, "curl", "-s", "-m", "1", "-o", "/dev/null", "-X", "POST",
            "-H", "'Content-Type: application/json'",
        ]
        if let token, !token.isEmpty { parts += ["-H", "'X-Finbar-Token: \(token)'"] }
        parts += ["--data-binary", "@-", "http://127.0.0.1:\(port)/event", ">/dev/null", "2>&1", "||", "true"]
        return parts.joined(separator: " ")
    }

    public struct InstallResult {
        public var settings: [String: Any]
        public var added: [String] = []
        public var updated: [String] = []
        public var changed: Bool { !added.isEmpty || !updated.isEmpty }
    }

    static func isOurs(_ hook: Any) -> Bool {
        ((hook as? [String: Any])?["command"] as? String)?.hasPrefix(marker) == true
    }

    public static func install(into settings: [String: Any], command: String, events: [String] = events) throws -> InstallResult {
        var result = InstallResult(settings: settings)
        var hooks: [String: Any] = [:]
        if let existing = settings["hooks"] {
            guard let dict = existing as? [String: Any] else { throw HookInstallerError.notAnObject("\"hooks\"") }
            hooks = dict
        }
        for event in events {
            var groups: [[String: Any]] = []
            if let existing = hooks[event] {
                guard let array = existing as? [Any], let typed = array as? [[String: Any]] else {
                    throw HookInstallerError.notAnObject("\"hooks.\(event)\"")
                }
                groups = typed
            }
            var found = false
            for g in groups.indices {
                guard var list = groups[g]["hooks"] as? [[String: Any]] else { continue }
                for h in list.indices where isOurs(list[h]) {
                    found = true
                    if list[h]["command"] as? String != command {
                        list[h]["command"] = command
                        groups[g]["hooks"] = list
                        result.updated.append(event)
                    }
                }
            }
            if !found {
                var group: [String: Any] = ["hooks": [["type": "command", "command": command, "timeout": 5]]]
                if toolEvents.contains(event) { group["matcher"] = "*" }
                groups.append(group)
                result.added.append(event)
            }
            hooks[event] = groups
        }
        if result.changed { result.settings["hooks"] = hooks }
        return result
    }

    public static func uninstall(from settings: [String: Any]) -> (settings: [String: Any], removed: Int) {
        guard var hooks = settings["hooks"] as? [String: Any] else { return (settings, 0) }
        var removed = 0
        for (event, value) in hooks {
            guard let groups = value as? [[String: Any]] else { continue }
            var kept: [[String: Any]] = []
            var touched = false
            for var group in groups {
                guard let list = group["hooks"] as? [Any] else { kept.append(group); continue }
                let remaining = list.filter { !isOurs($0) }
                if remaining.count == list.count { kept.append(group); continue }
                touched = true
                removed += list.count - remaining.count
                if !remaining.isEmpty {
                    group["hooks"] = remaining
                    kept.append(group)
                }
            }
            guard touched else { continue }
            if kept.isEmpty { hooks.removeValue(forKey: event) } else { hooks[event] = kept }
        }
        guard removed > 0 else { return (settings, 0) }
        var result = settings
        if hooks.isEmpty { result.removeValue(forKey: "hooks") } else { result["hooks"] = hooks }
        return (result, removed)
    }

    /// Events that currently have a Finbar hook.
    public static func installedEvents(in settings: [String: Any]) -> [String] {
        guard let hooks = settings["hooks"] as? [String: Any] else { return [] }
        return hooks.compactMap { event, value in
            let groups = value as? [[String: Any]] ?? []
            let has = groups.contains { ($0["hooks"] as? [Any])?.contains(where: isOurs) == true }
            return has ? event : nil
        }.sorted()
    }
}

/// Reads and writes a JSON settings file safely: size limit, backup, atomic write.
public struct JSONSettingsFile {
    public let url: URL
    public static let maxBytes = 4 * 1024 * 1024

    public init(url: URL) {
        self.url = url
    }

    public static var claudeCodeUser: JSONSettingsFile {
        JSONSettingsFile(url: URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude/settings.json"))
    }

    public var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    public func read() throws -> [String: Any] {
        guard exists else { return [:] }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= Self.maxBytes else { throw HookInstallerError.tooLarge }
        let data: Data
        do { data = try Data(contentsOf: url) } catch { throw HookInstallerError.unreadable(error.localizedDescription) }
        if data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) { return [:] }
        let object: Any
        do { object = try JSONSerialization.jsonObject(with: data) } catch {
            throw HookInstallerError.unreadable("invalid JSON (\(error.localizedDescription))")
        }
        guard let dict = object as? [String: Any] else { throw HookInstallerError.notAnObject("the settings file") }
        return dict
    }

    public static func encode(_ settings: [String: Any]) throws -> Data {
        var data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        data.append(0x0A)
        return data
    }

    /// Writes the settings, first copying the current file to `<name>.finbar-backup-<timestamp>`.
    /// Returns the backup URL, if one was made.
    @discardableResult
    public func write(_ settings: [String: Any], now: Date = Date()) throws -> URL? {
        let data = try Self.encode(settings)
        var backup: URL?
        if exists {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            let target = url.deletingLastPathComponent()
                .appendingPathComponent("\(url.lastPathComponent).finbar-backup-\(formatter.string(from: now))")
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.copyItem(at: url, to: target)
            backup = target
        } else {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        let permissions = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.posixPermissions]
        try data.write(to: url, options: .atomic)
        if let permissions { try? FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path) }
        return backup
    }
}
