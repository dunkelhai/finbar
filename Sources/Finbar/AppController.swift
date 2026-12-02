import AppKit
import FinbarCore
import os

extension NSTouchBarItem.Identifier {
    static let finbarStage = NSTouchBarItem.Identifier("io.github.dunkelhai.finbar.stage")
    static let finbarTray = NSTouchBarItem.Identifier("io.github.dunkelhai.finbar.tray")
    static let finbarPicker = NSTouchBarItem.Identifier("io.github.dunkelhai.finbar.picker")
}

/// Owns everything while the app runs: config, packs, state machine, event
/// sources and the Touch Bar.
final class AppController: NSObject, NSApplicationDelegate, NSTouchBarDelegate {
    private let options: RunOptions
    private let store: ConfigStore
    private let log = Logger(subsystem: FinbarInfo.bundleIdentifier, category: "app")

    private var config = FinbarConfig()
    private var discovery = PackLoader.Discovery(packs: [], failures: [])
    private var pack: Pack?
    private let machine = StateMachine()
    private var mapper = EventMapper(table: EventMapper.defaultTable)
    private var sources: [EventSource] = []

    private let touchBar = NSTouchBar()
    private var stage: StageView!
    private var trayItem: NSCustomTouchBarItem!
    private var isPresented = false

    private var shownState: MascotState?
    private var forcedState: MascotState?
    private var animationCache: [URL: GIFAnimation] = [:]
    private var timers: [Timer] = []
    private var signalSources: [DispatchSourceSignal] = []
    private var watchStamp = ""

    init(options: RunOptions, paths: AppPaths) {
        self.options = options
        self.store = ConfigStore(paths: paths)
    }

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            config = try store.loadOrCreate()
        } catch {
            Fatal.exit("Could not load the config: \(error)")
        }
        loadPacks()
        guard pack != nil else {
            Fatal.exit("No usable pack found. Built-in packs should be inside Finbar.app; " +
                       "your packs go in \(store.paths.userPacksDirectory.path).")
        }
        applyConfig()

        stage = StageView(width: CGFloat(config.stage.width))
        stage.onTap = { [weak self] in self?.stageTapped() }
        touchBar.delegate = self
        touchBar.defaultItemIdentifiers = [.finbarStage]

        trayItem = NSCustomTouchBarItem(identifier: .finbarTray)
        trayItem.view = NSButton(title: config.stage.trayIcon, target: self, action: #selector(trayTapped))
        PrivateTouchBar.addTrayItem(trayItem)
        PrivateTouchBar.setControlStripPresence(.finbarTray, true)
        PrivateTouchBar.showCloseBoxWhenFrontMost(config.stage.showCloseBox)
        present()

        refresh(force: true)
        stage.start()
        startSources()
        watchStamp = currentStamp()

        timers = [
            Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.refresh() },
            Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.reloadIfChanged() },
            // macOS sometimes drops the Control Strip button (sleep, ControlStrip restarts).
            Timer(timeInterval: 30, repeats: true) { _ in PrivateTouchBar.setControlStripPresence(.finbarTray, true) },
        ]
        timers.forEach { RunLoop.main.add($0, forMode: .common) }

        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            center.addObserver(self, selector: #selector(systemWoke), name: name, object: nil)
        }
        handleSignals()

        let mode = options.demo ? "demo mode" : "listening on 127.0.0.1:\(config.port)"
        say("Finbar \(FinbarInfo.version) running with pack '\(pack!.id)' (\(mode)). Press Ctrl-C to quit.")
    }

    func applicationWillTerminate(_ notification: Notification) {
        sources.forEach { $0.stop() }
        stage?.stop()
        PrivateTouchBar.dismiss(touchBar)
        if let trayItem {
            PrivateTouchBar.setControlStripPresence(.finbarTray, false)
            PrivateTouchBar.removeTrayItem(trayItem)
        }
    }

    private func handleSignals() {
        for sig in [SIGINT, SIGTERM] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            signalSources.append(source)
        }
    }

    @objc private func systemWoke() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self else { return }
            PrivateTouchBar.setControlStripPresence(.finbarTray, true)
            if self.isPresented { self.present() }
        }
    }

    // MARK: Touch Bar

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        let item = NSCustomTouchBarItem(identifier: identifier)
        switch identifier {
        case .finbarStage: item.view = stage
        case .finbarPicker: item.view = pickerView
        default: return nil
        }
        return item
    }

    // MARK: Pack picker

    private lazy var pickerStack: NSStackView = {
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 6
        return stack
    }()

    private lazy var pickerView: NSView = {
        let scroll = NSScrollView()
        scroll.hasHorizontalScroller = false
        scroll.drawsBackground = false
        scroll.documentView = pickerStack
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalToConstant: CGFloat(config.stage.width)).isActive = true
        return scroll
    }()

    private var pickerPacks: [String] = []
    private var pickerTimeout: DispatchWorkItem?
    private var isPickerOpen: Bool { touchBar.defaultItemIdentifiers == [.finbarPicker] }

    private func openPicker() {
        pickerStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        pickerPacks = discovery.packs.map(\.id)
        pickerStack.addArrangedSubview(button("✕", action: #selector(closePicker)))
        for (index, id) in pickerPacks.enumerated() {
            let name = discovery.pack(id: id)?.manifest.name ?? id
            let b = button(id == pack?.id ? "● \(name)" : name, action: #selector(pickPack(_:)))
            b.tag = index
            if id == pack?.id { b.bezelColor = .controlAccentColor }
            pickerStack.addArrangedSubview(b)
        }
        pickerStack.addArrangedSubview(button("Hide", action: #selector(hideFromPicker)))
        pickerStack.layoutSubtreeIfNeeded()
        pickerStack.frame = NSRect(origin: .zero, size: pickerStack.fittingSize)
        touchBar.defaultItemIdentifiers = [.finbarPicker]
        schedulePickerTimeout()
    }

    private func button(_ title: String, action: Selector) -> NSButton {
        NSButton(title: title, target: self, action: action)
    }

    private func schedulePickerTimeout() {
        pickerTimeout?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.closePicker() }
        pickerTimeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: work)
    }

    @objc private func closePicker() {
        pickerTimeout?.cancel()
        touchBar.defaultItemIdentifiers = [.finbarStage]
    }

    @objc private func hideFromPicker() {
        closePicker()
        hide()
    }

    @objc private func pickPack(_ sender: NSButton) {
        guard pickerPacks.indices.contains(sender.tag) else { return }
        let id = pickerPacks[sender.tag]
        closePicker()
        guard id != pack?.id else { return }
        config.pack = id
        do {
            try store.save(config)
        } catch {
            warn("Could not save the config: \(error)")
        }
        reloadIfChanged()
    }

    private func present() {
        // The close box setting only sticks when applied around presentation.
        PrivateTouchBar.showCloseBoxWhenFrontMost(config.stage.showCloseBox)
        PrivateTouchBar.present(touchBar, keepControlStrip: config.stage.showControlStrip, trayIdentifier: .finbarTray)
        PrivateTouchBar.showCloseBoxWhenFrontMost(config.stage.showCloseBox)
        isPresented = true
    }

    private func hide() {
        PrivateTouchBar.minimize(touchBar)
        isPresented = false
    }

    /// Control Strip button: shows the stage when hidden; otherwise toggles the pack picker.
    @objc private func trayTapped() {
        if !isPresented {
            present()
        } else if isPickerOpen {
            closePicker()
        } else {
            openPicker()
        }
    }

    private func stageTapped() {
        guard config.stage.reactToTouch, !options.demo else { return }
        machine.apply(.happy, session: "_touch", at: Date())
        refresh()
    }

    // MARK: Events

    private func startSources() {
        if options.demo {
            let states = DemoEventSource.order(packStates: pack?.stateNames ?? [])
            sources = [DemoEventSource(states: states)]
        } else {
            sources = [makeServer()]
        }
        for source in sources {
            do {
                try source.start { [weak self] event in
                    DispatchQueue.main.async { self?.handle(event) }
                }
            } catch {
                Fatal.exit("Could not start event source '\(source.id)': \(error)")
            }
        }
    }

    private func makeServer() -> HTTPEventServer {
        let server = HTTPEventServer(
            port: config.port,
            token: config.requireToken ? config.token : nil,
            decoders: [ClaudeCodeDecoder(), GenericDecoder()]
        )
        let port = config.port
        server.onReady = { result in
            guard case .failure(let error) = result else { return }
            DispatchQueue.main.async {
                Fatal.exit("\(error). Is another Finbar running, or is port \(port) in use? Change \"port\" in config.json.")
            }
        }
        return server
    }

    private func restartServer() {
        guard !options.demo else { return }
        sources.forEach { $0.stop() }
        startSources()
        say("Event server restarted on 127.0.0.1:\(config.port)")
    }

    private func handle(_ event: MascotEvent) {
        if event.source == "demo" {
            forcedState = event.explicitState
            refresh()
            return
        }
        let now = Date()
        switch mapper.action(for: event) {
        case .state(let state): machine.apply(state, session: event.session, at: now)
        case .endSession: machine.endSession(event.session, at: now)
        case .ignore: return
        }
        if options.verbose { say("event \(event.source)/\(event.name)\(event.tool.map { ":" + $0 } ?? "")") }
        refresh()
    }

    // MARK: Rendering

    private func refresh(force: Bool = false) {
        guard let pack, stage != nil else { return }
        let state = forcedState ?? machine.current(at: Date())
        guard force || state != shownState else { return }
        shownState = state

        var spec = pack.resolved(state)
        var gif = spec.gifs.randomElement()!
        var animation = animation(for: gif, smooth: !pack.manifest.pixelArt)
        if animation == nil, spec.state != .idle {
            spec = pack.resolved(.idle)
            gif = spec.gifs.randomElement()!
            animation = self.animation(for: gif, smooth: !pack.manifest.pixelArt)
        }
        guard let animation else {
            stage.clear()
            return
        }
        stage.show(spec, gif: gif, animation: animation, pixelArt: pack.manifest.pixelArt, facing: pack.manifest.facing)
        if options.verbose || options.demo {
            let note = spec.state == state ? "" : " (no GIF, showing idle)"
            say("state → \(state)\(note)")
        }
    }

    private func animation(for gif: ResolvedGIF, smooth: Bool) -> GIFAnimation? {
        if let cached = animationCache[gif.url] { return cached }
        do {
            let animation = try GIFDecoder.decode(url: gif.url, smooth: smooth)
            animationCache[gif.url] = animation
            return animation
        } catch {
            warn("\(error)")
            return nil
        }
    }

    // MARK: Config and packs

    private func loadPacks() {
        discovery = Locations.discoverPacks(paths: store.paths, extra: options.packsDir)
        for failure in discovery.failures {
            warn("Skipping pack \(failure.directory.lastPathComponent): \(failure.error)")
        }
        let wanted = options.pack ?? config.pack
        if let chosen = discovery.pack(id: wanted) {
            pack = chosen
        } else {
            let fallback = discovery.pack(id: FinbarInfo.defaultPack) ?? discovery.packs.first
            if let fallback { warn("Pack '\(wanted)' not found; using '\(fallback.id)'. Run `finbar pack list`.") }
            pack = fallback
        }
        animationCache.removeAll()
    }

    private func applyConfig() {
        mapper = EventMapper(table: config.events)
        machine.update(rules: config.stateRules(packDurations: pack?.durations ?? [:]))
        stage?.stageWidth = CGFloat(config.stage.width)
    }

    /// A fingerprint of the config file and the pack folders, to notice edits.
    private func currentStamp() -> String {
        var parts = [store.modificationDate()?.timeIntervalSince1970.description ?? "-"]
        var folders = [store.paths.userPacksDirectory]
        if let packDir = pack?.directory { folders.append(packDir) }
        if let extra = options.packsDir { folders.append(URL(fileURLWithPath: extra)) }
        for folder in folders {
            let entries = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            parts.append(folder.path)
            for entry in entries.sorted(by: { $0.path < $1.path }) {
                let date = (try? entry.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                parts.append("\(entry.lastPathComponent)@\(date.timeIntervalSince1970)")
            }
        }
        return parts.joined(separator: "|")
    }

    private func reloadIfChanged() {
        let stamp = currentStamp()
        guard stamp != watchStamp else { return }
        watchStamp = stamp
        let oldConfig = config
        do {
            config = try store.load()
        } catch {
            warn("Ignoring config change: \(error)")
        }
        let oldPack = pack?.id
        loadPacks()
        applyConfig()
        configDidChange(from: oldConfig)
        if pack?.id != oldPack { say("Pack changed to '\(pack?.id ?? "-")'") }
        watchStamp = currentStamp()
        refresh(force: true)
    }

    /// Hook for things that must restart when the config changes.
    private func configDidChange(from old: FinbarConfig) {
        if old.port != config.port || old.token != config.token || old.requireToken != config.requireToken {
            restartServer()
        }
        if old.stage.showControlStrip != config.stage.showControlStrip, isPresented { present() }
        if old.stage.showCloseBox != config.stage.showCloseBox {
            PrivateTouchBar.showCloseBoxWhenFrontMost(config.stage.showCloseBox)
        }
        if old.stage.trayIcon != config.stage.trayIcon, let button = trayItem.view as? NSButton {
            button.title = config.stage.trayIcon
        }
    }

    // MARK: Output

    private func say(_ message: String) {
        print(message)
        fflush(stdout)
    }

    private func warn(_ message: String) {
        log.warning("\(message, privacy: .public)")
        FileHandle.standardError.write(Data(("warning: " + message + "\n").utf8))
    }
}
