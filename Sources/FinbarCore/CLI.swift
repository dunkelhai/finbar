import Foundation

/// Options for running the app.
public struct RunOptions: Equatable {
    /// Cycle through every state instead of listening for events.
    public var demo = false
    /// Run even if this Mac does not look like it has a Touch Bar.
    public var force = false
    /// Print state changes to stdout.
    public var verbose = false
    /// Extra folder of packs (for development), searched after the user folder.
    public var packsDir: String?
    /// Use this pack for this run without changing the config.
    public var pack: String?

    public init() {}
}

public enum HookAction: String, Equatable {
    case install, uninstall, status
}

public enum CLICommand: Equatable {
    case run(RunOptions)
    case send(state: String)
    case hooks(HookAction, dryRun: Bool)
    case packList
    case packUse(String)
    case packNew(String, dir: String?)
    case packValidate(String)
    case packInstall(String, force: Bool)
    case configPath
    case version
    case help
}

public struct CLIError: Error, CustomStringConvertible {
    public let description: String
    init(_ message: String) { description = message }
}

public enum CLI {
    public static let help = """
    Finbar \(FinbarInfo.version) — an animated mascot for the MacBook Pro Touch Bar.

    USAGE
      finbar [run options]          Start the app (this is what the .app does).
      finbar <command> [options]

    RUN OPTIONS
      --demo                Cycle through every state (no events needed).
      --pack <id>           Use this pack for this run only.
      --packs-dir <path>    Also load packs from this folder.
      --verbose             Print state changes.
      --force               Start even if no Touch Bar is detected.

    COMMANDS
      send <state>          Show a state now (needs the app running), e.g. `finbar send happy`.
      hooks install         Add Finbar's hooks to ~/.claude/settings.json (with a backup).
      hooks uninstall       Remove only Finbar's hooks from ~/.claude/settings.json.
      hooks status          Show whether the hooks are installed.
                            Add --dry-run to install/uninstall to preview without writing.
      pack list             List packs (built-in and yours) and their states.
      pack use <id>         Switch to a pack (the running app picks it up in ~2 s).
      pack new <id>         Create an empty pack in your packs folder to fill with GIFs
                            (--dir <folder> to create it elsewhere, e.g. --dir my-packs).
      pack validate <path>  Check a pack folder and decode every GIF.
      pack install <path>   Copy a pack folder into your packs folder (--force to replace).
      config path           Print where config.json and your packs live.
      version               Print the version.
      help                  Show this help.
    """

    public static func parse(_ args: [String]) throws -> CLICommand {
        guard let first = args.first else { return .run(RunOptions()) }
        if first.hasPrefix("-") && !["-h", "--help", "--version"].contains(first) {
            return .run(try parseRun(args))
        }
        let rest = Array(args.dropFirst())
        switch first {
        case "run":
            return .run(try parseRun(rest))
        case "help", "-h", "--help":
            return .help
        case "version", "--version":
            return .version
        case "send":
            guard rest.count == 1 else { throw CLIError("usage: finbar send <state>") }
            guard MascotState.isValidName(rest[0]) else { throw CLIError("'\(rest[0])' is not a valid state name") }
            return .send(state: rest[0])
        case "hooks":
            guard let name = rest.first, let action = HookAction(rawValue: name) else {
                throw CLIError("usage: finbar hooks install|uninstall|status [--dry-run]")
            }
            let flags = rest.dropFirst()
            guard flags.allSatisfy({ $0 == "--dry-run" }) else { throw CLIError("unknown option: \(flags.joined(separator: " "))") }
            return .hooks(action, dryRun: flags.contains("--dry-run"))
        case "pack":
            return try parsePack(rest)
        case "config":
            guard rest == ["path"] else { throw CLIError("usage: finbar config path") }
            return .configPath
        default:
            throw CLIError("unknown command '\(first)'. Run `finbar help`.")
        }
    }

    static func parsePack(_ args: [String]) throws -> CLICommand {
        let usage = "usage: finbar pack list | use <id> | new <id> [--dir <folder>] | validate <path> | install <path> [--force]"
        guard let sub = args.first else { throw CLIError(usage) }
        let rest = Array(args.dropFirst())
        switch (sub, rest.count) {
        case ("list", 0): return .packList
        case ("use", 1): return .packUse(rest[0])
        case ("new", 1), ("new", 3):
            guard PackLoader.isValidID(rest[0]) else { throw CLIError("'\(rest[0])': use letters, digits, '.', '_' and '-' (no spaces)") }
            if rest.count == 3 {
                guard rest[1] == "--dir" else { throw CLIError(usage) }
                return .packNew(rest[0], dir: rest[2])
            }
            return .packNew(rest[0], dir: nil)
        case ("validate", 1): return .packValidate(rest[0])
        case ("install", 1): return .packInstall(rest[0], force: false)
        case ("install", 2) where rest.contains("--force"):
            return .packInstall(rest.first { $0 != "--force" } ?? "", force: true)
        default: throw CLIError(usage)
        }
    }

    static func parseRun(_ args: [String]) throws -> RunOptions {
        var options = RunOptions()
        var iterator = args.makeIterator()
        while let arg = iterator.next() {
            switch arg {
            case "--demo": options.demo = true
            case "--force": options.force = true
            case "--verbose", "-v": options.verbose = true
            case "--packs-dir":
                guard let value = iterator.next() else { throw CLIError("--packs-dir needs a path") }
                options.packsDir = value
            case "--pack":
                guard let value = iterator.next() else { throw CLIError("--pack needs a pack id") }
                options.pack = value
            default:
                // macOS may pass -psn_… when launched from Finder on old systems; ignore it.
                if arg.hasPrefix("-psn_") { continue }
                throw CLIError("unknown option '\(arg)'. Run `finbar help`.")
            }
        }
        return options
    }
}
