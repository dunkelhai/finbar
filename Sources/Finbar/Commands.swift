import Foundation
import FinbarCore

/// Command-line commands that do not start the app.
enum Commands {
    static let paths = AppPaths.standard()

    static func loadConfig() -> FinbarConfig {
        do {
            return try ConfigStore(paths: paths).loadOrCreate()
        } catch {
            fail("\(error)")
        }
    }

    static func printError(_ message: String) {
        FileHandle.standardError.write(Data(("error: " + message + "\n").utf8))
    }

    // MARK: send

    /// `finbar send <state>`: asks the running app to show a state.
    static func send(state: String) -> Int32 {
        let config = loadConfig()
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(config.port)/event")!, timeoutInterval: 3)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("generic", forHTTPHeaderField: "X-Finbar-Source")
        if config.requireToken { request.setValue(config.token, forHTTPHeaderField: "X-Finbar-Token") }
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["state": state, "session": "cli"])

        let done = DispatchSemaphore(value: 0)
        var status = -1
        var failure: String?
        URLSession.shared.dataTask(with: request) { _, response, error in
            status = (response as? HTTPURLResponse)?.statusCode ?? -1
            failure = error?.localizedDescription
            done.signal()
        }.resume()
        done.wait()

        switch status {
        case 204:
            print("Sent '\(state)'.")
            return 0
        case -1:
            printError("Finbar is not running on port \(config.port) (\(failure ?? "no response")).")
            return 1
        default:
            printError("Finbar answered HTTP \(status).")
            return 1
        }
    }

    // MARK: hooks

    static func hooks(_ action: HookAction, dryRun: Bool) -> Int32 {
        let file = JSONSettingsFile.claudeCodeUser
        let settings: [String: Any]
        do { settings = try file.read() } catch {
            printError("\(file.url.path): \(error)")
            return 1
        }
        switch action {
        case .status:
            let events = HookInstaller.installedEvents(in: settings)
            if events.isEmpty {
                print("Finbar hooks are not installed in \(file.url.path). Run `finbar hooks install`.")
            } else {
                print("Finbar hooks installed in \(file.url.path) for: \(events.joined(separator: ", "))")
                let missing = Set(HookInstaller.events).subtracting(events)
                if !missing.isEmpty { print("Missing: \(missing.sorted().joined(separator: ", ")) (run `finbar hooks install` again)") }
            }
            return 0

        case .install:
            let config = loadConfig()
            let command = HookInstaller.command(port: config.port, token: config.requireToken ? config.token : nil)
            let result: HookInstaller.InstallResult
            do { result = try HookInstaller.install(into: settings, command: command) } catch {
                printError("\(error)")
                return 1
            }
            guard result.changed else {
                print("Finbar hooks are already installed and up to date in \(file.url.path).")
                return 0
            }
            if !result.added.isEmpty { print("Adding hooks: \(result.added.joined(separator: ", "))") }
            if !result.updated.isEmpty { print("Updating hooks: \(result.updated.joined(separator: ", "))") }
            return write(result.settings, to: file, dryRun: dryRun)

        case .uninstall:
            let (updated, removed) = HookInstaller.uninstall(from: settings)
            guard removed > 0 else {
                print("No Finbar hooks found in \(file.url.path).")
                return 0
            }
            print("Removing \(removed) Finbar hook(s); your other hooks stay as they are.")
            return write(updated, to: file, dryRun: dryRun)
        }
    }

    private static func write(_ settings: [String: Any], to file: JSONSettingsFile, dryRun: Bool) -> Int32 {
        if dryRun {
            print("--dry-run: \(file.url.path) would become:\n")
            if let data = try? JSONSettingsFile.encode(settings) { print(String(decoding: data, as: UTF8.self)) }
            return 0
        }
        do {
            if let backup = try file.write(settings) { print("Backup saved to \(backup.path)") }
            print("Updated \(file.url.path). Restart Claude Code sessions to pick up the change.")
            return 0
        } catch {
            printError("could not write \(file.url.path): \(error)")
            return 1
        }
    }

    // MARK: packs

    static func packList() -> Int32 {
        let config = loadConfig()
        let discovery = Locations.discoverPacks(paths: paths)
        print("Packs (active: \(config.pack)):\n")
        for pack in discovery.packs {
            let marker = pack.id == config.pack ? "*" : " "
            let origin = pack.isBuiltIn ? "built-in" : "yours"
            print("\(marker) \(pack.id)  —  \(pack.manifest.name) by \(pack.manifest.author) [\(pack.manifest.license), \(origin)]")
            print("    states: \(pack.stateNames.joined(separator: ", "))")
        }
        for failure in discovery.failures {
            print("! \(failure.directory.lastPathComponent)  —  not loaded: \(failure.error)")
        }
        print("\nYour packs folder: \(paths.userPacksDirectory.path)")
        return 0
    }

    static func packUse(_ id: String) -> Int32 {
        let store = ConfigStore(paths: paths)
        var config = loadConfig()
        let discovery = Locations.discoverPacks(paths: paths)
        guard discovery.pack(id: id) != nil else {
            if let failure = discovery.failures.first(where: { $0.directory.lastPathComponent == id }) {
                printError("pack '\(id)' is not valid: \(failure.error)")
            } else {
                printError("no pack named '\(id)'. Run `finbar pack list`.")
            }
            return 1
        }
        config.pack = id
        do { try store.save(config) } catch {
            printError("\(error)")
            return 1
        }
        print("Now using '\(id)'. A running Finbar switches within a couple of seconds.")
        return 0
    }

    static func packNew(_ id: String, dir: String?) -> Int32 {
        let base = dir.map { URL(fileURLWithPath: $0) } ?? paths.userPacksDirectory
        do {
            let folder = try PackInstaller.createTemplate(id: id, in: base)
            print("Created \(folder.path)")
            print("Add idle.gif (required) and any other state GIFs, then run:")
            if dir != nil {
                print("  finbar pack install \(folder.path)")
            }
            print("  finbar pack use \(id)")
            return 0
        } catch {
            printError("\(error)")
            return 1
        }
    }

    static func packValidate(_ path: String) -> Int32 {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        do {
            let pack = try PackLoader().load(directory: url)
            print("\(pack.manifest.name) by \(pack.manifest.author) [\(pack.manifest.license)]")
            var ok = true
            for name in pack.stateNames {
                let state = pack.states[name]!
                for gif in state.gifs {
                    do {
                        let animation = try GIFDecoder.decode(url: gif.url, smooth: !pack.manifest.pixelArt)
                        let size = "\(Int(animation.pixelSize.width))x\(Int(animation.pixelSize.height))"
                        print("  ✓ \(name): \(gif.url.lastPathComponent) — \(animation.frames.count) frames, \(size) px, \(String(format: "%.1f", animation.duration)) s, \(state.motion.rawValue)")
                    } catch {
                        ok = false
                        print("  ✗ \(name): \(error)")
                    }
                }
            }
            let missing = MascotState.builtIn.map(\.name).filter { pack.states[$0] == nil }
            if !missing.isEmpty { print("  (no GIF for \(missing.joined(separator: ", ")): they will show idle)") }
            print(ok ? "Pack is valid." : "Pack has problems.")
            return ok ? 0 : 1
        } catch {
            printError("\(error)")
            return 1
        }
    }

    static func packInstall(_ path: String, force: Bool) -> Int32 {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        do {
            let pack = try PackLoader().load(directory: url)
            let target = try PackInstaller.install(pack, into: paths.userPacksDirectory, force: force)
            print("Installed '\(pack.id)' to \(target.path). Switch to it with `finbar pack use \(pack.id)`.")
            return 0
        } catch {
            printError("\(url.lastPathComponent): \(error)")
            return 1
        }
    }
}
