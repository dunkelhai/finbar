import Foundation

public enum PackInstallError: Error, CustomStringConvertible {
    case alreadyExists(String)
    case notAFolder(String)

    public var description: String {
        switch self {
        case .alreadyExists(let path): return "\(path) already exists (use --force to replace it)"
        case .notAFolder(let path): return "\(path) is not a folder"
        }
    }
}

/// Creates and copies packs.
public enum PackInstaller {
    /// Copies a validated pack into `destination/<id>`. Only `pack.json`, the GIFs the
    /// pack uses and top-level license/readme files are copied — never anything else.
    @discardableResult
    public static func install(_ pack: Pack, into destination: URL, force: Bool) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let target = destination.appendingPathComponent(pack.id, isDirectory: true)
        if fm.fileExists(atPath: target.path) && !force { throw PackInstallError.alreadyExists(target.path) }

        let staging = destination.appendingPathComponent(".\(pack.id).installing-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        let root = pack.directory.resolvingSymlinksInPath().standardizedFileURL
        var files = Set(pack.states.values.flatMap { $0.gifs.map(\.url) })
        files.insert(root.appendingPathComponent("pack.json"))
        let extras = (try? fm.contentsOfDirectory(atPath: root.path)) ?? []
        for name in extras where ["license", "readme", "credits"].contains(where: { name.lowercased().hasPrefix($0) }) {
            let url = root.appendingPathComponent(name)
            var isDirectory: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue,
               (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) ?? 0 <= 256 * 1024 {
                files.insert(url)
            }
        }
        for file in files {
            let resolved = file.resolvingSymlinksInPath().standardizedFileURL
            guard resolved.path.hasPrefix(root.path + "/") else { continue }
            let relative = String(resolved.path.dropFirst(root.path.count + 1))
            let destinationFile = staging.appendingPathComponent(relative)
            try fm.createDirectory(at: destinationFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: resolved, to: destinationFile)
        }
        if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
        try fm.moveItem(at: staging, to: target)
        return target
    }

    public static let templateReadme = """
    Finbar pack
    ===========

    Drop GIFs in this folder named after the state they belong to:

      idle.gif        required: every missing state falls back to it
      thinking.gif    the agent is thinking about your prompt
      working.gif     a tool is running
      happy.gif       the task finished (shown for a few seconds)
      error.gif       a tool failed (shown for a few seconds)
      waiting.gif     the agent is waiting for you (permission, question)
      sleeping.gif    nothing happened for 30 minutes

    Several GIFs for one state: idle-1.gif, idle-2.gif… (one is picked at random).
    Any other name becomes a custom state (e.g. coding.gif → state "coding") that you
    can map to events in config.json, e.g. "PreToolUse:Edit": "coding".

    Any size works: GIFs are scaled to the Touch Bar height (30 pt). For crisp pixel
    art set "pixelArt": true in pack.json; tools/make-pack turns sprite sheets into GIFs.

    Fine-tune a state in pack.json (all keys optional):

      "states": {
        "idle":    { "gifs": ["idle.gif"], "motion": "walk", "speed": 20 },
        "working": { "gifs": [{ "file": "working.gif", "offsetY": -2, "scale": 0.9 }], "motion": "walk", "speed": 60 },
        "happy":   { "gifs": ["happy.gif"], "motion": "stay", "position": "center" },
        "coding":  { "gifs": ["coding.gif"], "duration": 5 }
      }

      motion:   "walk" (move side to side) or "stay"
      position: "left", "center", "right" or "current" (for "stay")
      duration: seconds before a custom state returns to idle

    Check it with `finbar pack validate <folder>` and switch with `finbar pack use <id>`.
    Only publish GIFs you have the right to share.
    """

    /// Creates `<destination>/<id>` with a starter pack.json and instructions.
    @discardableResult
    public static func createTemplate(id: String, in destination: URL) throws -> URL {
        let fm = FileManager.default
        let target = destination.appendingPathComponent(id, isDirectory: true)
        if fm.fileExists(atPath: target.path) { throw PackInstallError.alreadyExists(target.path) }
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        let manifest: [String: Any] = [
            "schemaVersion": PackManifest.currentSchemaVersion,
            "name": id,
            "author": "me",
            "license": "LicenseRef-Personal",
            "description": "My personal Finbar pack",
            "pixelArt": false,
            "facing": "right",
            "states": [String: Any](),
        ]
        let data = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: target.appendingPathComponent("pack.json"))
        try Data(templateReadme.utf8).write(to: target.appendingPathComponent("README.txt"))
        return target
    }
}
