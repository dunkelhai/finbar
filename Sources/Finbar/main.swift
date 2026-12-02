import AppKit
import FinbarCore

func runApp(_ options: RunOptions) -> Never {
    let model = TouchBarSupport.currentModel()
    if !options.force && !TouchBarSupport.hasTouchBar(model: model) {
        Fatal.exit("""
        This Mac (\(model)) does not have a Touch Bar. Finbar needs a MacBook Pro with a \
        Touch Bar (2016–2022). Use --force to start anyway.
        """, code: 2)
    }
    let missing = PrivateTouchBar.missingPieces
    if !missing.isEmpty {
        Fatal.exit("This version of macOS lacks the Touch Bar APIs Finbar needs: \(missing.joined(separator: ", ")).", code: 3)
    }
    if let bundleID = Bundle.main.bundleIdentifier,
       NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).contains(where: { $0 != .current }) {
        Fatal.exit("Finbar is already running.", code: 4)
    }

    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let controller = AppController(options: options, paths: .standard())
    app.delegate = controller
    app.run()
    exit(0)
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data(("error: " + message + "\n").utf8))
    exit(1)
}

let command: CLICommand
do {
    command = try CLI.parse(Array(CommandLine.arguments.dropFirst()))
} catch {
    fail("\(error)")
}

switch command {
case .run(let options):
    runApp(options)
case .help:
    print(CLI.help)
case .version:
    print(FinbarInfo.version)
case .send(let state):
    exit(Commands.send(state: state))
case .hooks(let action, let dryRun):
    exit(Commands.hooks(action, dryRun: dryRun))
case .packList:
    exit(Commands.packList())
case .packUse(let id):
    exit(Commands.packUse(id))
case .packNew(let id, let dir):
    exit(Commands.packNew(id, dir: dir))
case .packValidate(let path):
    exit(Commands.packValidate(path))
case .packInstall(let path, let force):
    exit(Commands.packInstall(path, force: force))
case .configPath:
    let paths = AppPaths.standard()
    print("config: \(paths.configFile.path)")
    print("packs:  \(paths.userPacksDirectory.path)")
}
