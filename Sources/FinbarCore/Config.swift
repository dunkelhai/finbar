import Foundation
import Security

/// Where Finbar keeps its files.
public struct AppPaths: Equatable {
    public let supportDirectory: URL

    public init(supportDirectory: URL) {
        self.supportDirectory = supportDirectory
    }

    /// `~/Library/Application Support/Finbar`
    public static func standard() -> AppPaths {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return AppPaths(supportDirectory: base.appendingPathComponent(FinbarInfo.appName, isDirectory: true))
    }

    public var configFile: URL { supportDirectory.appendingPathComponent("config.json") }
    public var userPacksDirectory: URL { supportDirectory.appendingPathComponent("packs", isDirectory: true) }
}

/// Stage (Touch Bar) settings.
public struct StageConfig: Codable, Equatable {
    /// Width of the stage in points. The Touch Bar app area is roughly 600–700 pt
    /// wide with the Control Strip collapsed; items that do not fit are hidden by macOS.
    public var width: Double = 560
    /// Keep the Control Strip (brightness, volume…) visible next to the stage.
    public var showControlStrip: Bool = true
    /// Show the system "x" close box at the left of the stage.
    public var showCloseBox: Bool = false
    /// Tapping the mascot plays the `happy` state.
    public var reactToTouch: Bool = true
    /// The emoji shown in the Control Strip button.
    public var trayIcon: String = "🦈"

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = StageConfig()
        width = try c.decodeIfPresent(Double.self, forKey: .width) ?? d.width
        showControlStrip = try c.decodeIfPresent(Bool.self, forKey: .showControlStrip) ?? d.showControlStrip
        showCloseBox = try c.decodeIfPresent(Bool.self, forKey: .showCloseBox) ?? d.showCloseBox
        reactToTouch = try c.decodeIfPresent(Bool.self, forKey: .reactToTouch) ?? d.reactToTouch
        trayIcon = try c.decodeIfPresent(String.self, forKey: .trayIcon) ?? d.trayIcon
    }
}

/// Timers, in the units their names say.
public struct TimerConfig: Codable, Equatable {
    public var happySeconds: Double = 3
    public var errorSeconds: Double = 5
    public var staleAfterMinutes: Double = 10
    public var sleepAfterMinutes: Double = 30

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = TimerConfig()
        happySeconds = try c.decodeIfPresent(Double.self, forKey: .happySeconds) ?? d.happySeconds
        errorSeconds = try c.decodeIfPresent(Double.self, forKey: .errorSeconds) ?? d.errorSeconds
        staleAfterMinutes = try c.decodeIfPresent(Double.self, forKey: .staleAfterMinutes) ?? d.staleAfterMinutes
        sleepAfterMinutes = try c.decodeIfPresent(Double.self, forKey: .sleepAfterMinutes) ?? d.sleepAfterMinutes
    }
}

/// The contents of `config.json`. Every key is optional; missing keys use defaults.
public struct FinbarConfig: Codable, Equatable {
    public var port: UInt16 = FinbarInfo.defaultPort
    /// Shared secret sent by hooks in `X-Finbar-Token`. Generated on first run.
    public var token: String = ""
    public var requireToken: Bool = true
    /// Folder name of the active pack.
    public var pack: String = FinbarInfo.defaultPack
    public var stage = StageConfig()
    public var timers = TimerConfig()
    /// Which state wins when several sessions disagree (first wins).
    public var priority: [String] = StateRules.defaultPriority
    /// Event → state tables, one per source. See `EventMapper`.
    public var events: [String: [String: String]] = EventMapper.defaultTable

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = FinbarConfig()
        port = try c.decodeIfPresent(UInt16.self, forKey: .port) ?? d.port
        token = try c.decodeIfPresent(String.self, forKey: .token) ?? d.token
        requireToken = try c.decodeIfPresent(Bool.self, forKey: .requireToken) ?? d.requireToken
        pack = try c.decodeIfPresent(String.self, forKey: .pack) ?? d.pack
        stage = try c.decodeIfPresent(StageConfig.self, forKey: .stage) ?? d.stage
        timers = try c.decodeIfPresent(TimerConfig.self, forKey: .timers) ?? d.timers
        priority = try c.decodeIfPresent([String].self, forKey: .priority) ?? d.priority
        events = try c.decodeIfPresent([String: [String: String]].self, forKey: .events) ?? d.events
    }

    /// Checks values and returns human-readable problems.
    public func validate() -> [String] {
        var problems: [String] = []
        if port < 1024 { problems.append("port must be 1024 or higher") }
        if requireToken && token.count < 16 { problems.append("token must have at least 16 characters when requireToken is true") }
        if !(100...1400).contains(stage.width) { problems.append("stage.width must be between 100 and 1400") }
        if timers.happySeconds <= 0 || timers.errorSeconds <= 0 { problems.append("timers must be positive") }
        if timers.staleAfterMinutes <= 0 || timers.sleepAfterMinutes <= 0 { problems.append("timers must be positive") }
        for name in priority where !MascotState.isValidName(name) { problems.append("priority has an invalid state name '\(name)'") }
        for (source, table) in events {
            for (key, value) in table where value != EventMapper.endSession && value != EventMapper.ignore && !MascotState.isValidName(value) {
                problems.append("events.\(source).\(key): '\(value)' is not a valid state")
            }
        }
        return problems
    }

    /// State machine rules derived from this config plus per-state durations from the pack.
    public func stateRules(packDurations: [String: Double] = [:]) -> StateRules {
        var durations = packDurations
        durations[MascotState.happy.name] = timers.happySeconds
        durations[MascotState.error.name] = timers.errorSeconds
        return StateRules(
            durations: durations,
            staleAfter: timers.staleAfterMinutes * 60,
            sleepAfter: timers.sleepAfterMinutes * 60,
            priority: priority
        )
    }

    public static func generateToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 24)
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
            bytes = (0..<24).map { _ in UInt8.random(in: 0...255) }
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}

public enum ConfigError: Error, CustomStringConvertible {
    case tooLarge(URL)
    case unreadable(URL, String)
    case invalid([String])

    public var description: String {
        switch self {
        case .tooLarge(let url): return "\(url.path) is larger than 256 KB"
        case .unreadable(let url, let reason): return "Could not read \(url.path): \(reason)"
        case .invalid(let problems): return "Invalid config:\n  - " + problems.joined(separator: "\n  - ")
        }
    }
}

/// Reads and writes `config.json`.
public final class ConfigStore {
    public static let maxBytes = 256 * 1024
    public let paths: AppPaths

    public init(paths: AppPaths) {
        self.paths = paths
    }

    /// Loads the config, creating it (with a fresh token) when it does not exist yet.
    public func loadOrCreate() throws -> FinbarConfig {
        let url = paths.configFile
        if !FileManager.default.fileExists(atPath: url.path) {
            var config = FinbarConfig()
            config.token = FinbarConfig.generateToken()
            try save(config)
            return config
        }
        return try load()
    }

    public func load() throws -> FinbarConfig {
        let url = paths.configFile
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        if let size = attributes?[.size] as? Int, size > Self.maxBytes { throw ConfigError.tooLarge(url) }
        let data: Data
        do { data = try Data(contentsOf: url) } catch { throw ConfigError.unreadable(url, error.localizedDescription) }
        let config: FinbarConfig
        do {
            config = try JSONDecoder().decode(FinbarConfig.self, from: data)
        } catch {
            throw ConfigError.unreadable(url, Self.describe(error))
        }
        let problems = config.validate()
        if !problems.isEmpty { throw ConfigError.invalid(problems) }
        return config
    }

    public func save(_ config: FinbarConfig) throws {
        try FileManager.default.createDirectory(at: paths.supportDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(config)
        try data.write(to: paths.configFile, options: .atomic)
        // The file holds the hook token, so only the user may read it.
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: paths.configFile.path)
    }

    public func modificationDate() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: paths.configFile.path))?[.modificationDate] as? Date
    }

    static func describe(_ error: Error) -> String {
        guard let error = error as? DecodingError else { return error.localizedDescription }
        switch error {
        case .typeMismatch(_, let ctx), .valueNotFound(_, let ctx), .keyNotFound(_, let ctx), .dataCorrupted(let ctx):
            let path = ctx.codingPath.map(\.stringValue).joined(separator: ".")
            return path.isEmpty ? ctx.debugDescription : "\(path): \(ctx.debugDescription)"
        @unknown default:
            return error.localizedDescription
        }
    }
}
