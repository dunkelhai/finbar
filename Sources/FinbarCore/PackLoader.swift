import Foundation

public struct PackLimits: Equatable, Sendable {
    public var maxManifestBytes = 64 * 1024
    public var maxGIFBytes = 8 * 1024 * 1024
    public var maxGIFs = 64
    public var maxStates = 32

    public init() {}
}

public enum PackError: Error, CustomStringConvertible, Equatable {
    case invalidID(String)
    case manifestMissing(String)
    case manifestTooLarge(String)
    case invalidManifest(String)
    case invalidPath(String)
    case fileMissing(String)
    case fileTooLarge(String)
    case notGIF(String)
    case noIdle
    case tooMany(String)

    public var description: String {
        switch self {
        case .invalidID(let id): return "'\(id)' is not a valid pack folder name (use letters, digits, '.', '_' and '-', no spaces)"
        case .manifestMissing(let path): return "pack.json not found in \(path)"
        case .manifestTooLarge(let path): return "\(path) is too large"
        case .invalidManifest(let reason): return "pack.json: \(reason)"
        case .invalidPath(let path): return "'\(path)' is not allowed: use a .gif file name inside the pack folder (no '..', no absolute paths)"
        case .fileMissing(let path): return "'\(path)' does not exist"
        case .fileTooLarge(let path): return "'\(path)' is larger than the limit"
        case .notGIF(let path): return "'\(path)' is not a GIF file"
        case .noIdle: return "the pack has no idle GIF (add idle.gif); every missing state falls back to idle"
        case .tooMany(let what): return "too many \(what)"
        }
    }
}

/// A validated GIF of a pack.
public struct ResolvedGIF: Equatable, Sendable {
    public let url: URL
    public let offsetY: Double
    public let scale: Double
}

/// A validated state of a pack, with defaults filled in.
public struct ResolvedState: Equatable, Sendable {
    public let state: MascotState
    public let gifs: [ResolvedGIF]
    public let motion: Motion
    public let speed: Double
    public let position: StagePosition
    public let duration: Double?
}

/// A loaded, validated pack.
public struct Pack: Equatable, Sendable {
    public let id: String
    public let directory: URL
    public let isBuiltIn: Bool
    public let manifest: PackManifest
    public let states: [String: ResolvedState]

    /// The state's settings, or `idle` when the pack has no GIF for it.
    public func resolved(_ state: MascotState) -> ResolvedState {
        states[state.name] ?? states[MascotState.idle.name]!
    }

    public var stateNames: [String] { states.keys.sorted() }

    /// Durations of custom states, for the state machine.
    public var durations: [String: Double] {
        states.compactMapValues(\.duration)
    }
}

/// Reads and validates packs.
///
/// A pack is a folder whose name is its id, holding `pack.json` and GIFs.
/// Paths in the manifest must be plain relative `.gif` paths that stay inside
/// the folder (symlinks are resolved before checking). Nothing else is read.
public struct PackLoader {
    public var limits: PackLimits

    public init(limits: PackLimits = PackLimits()) {
        self.limits = limits
    }

    public static func isValidID(_ id: String) -> Bool {
        let scalars = Array(id.unicodeScalars)
        guard (1...64).contains(scalars.count), let first = scalars.first else { return false }
        func isAlnum(_ s: Unicode.Scalar) -> Bool {
            ("a"..."z").contains(s) || ("A"..."Z").contains(s) || ("0"..."9").contains(s)
        }
        return isAlnum(first) && scalars.allSatisfy { isAlnum($0) || $0 == "." || $0 == "_" || $0 == "-" }
    }

    static func defaultMotion(for state: MascotState) -> (Motion, Double) {
        switch state {
        case .idle: return (.walk, 18)
        case .working: return (.walk, 45)
        default: return (.stay, 0)
        }
    }

    // MARK: Loading

    public func load(directory: URL, isBuiltIn: Bool = false) throws -> Pack {
        let id = directory.lastPathComponent
        guard Self.isValidID(id) else { throw PackError.invalidID(id) }
        let manifestURL = directory.appendingPathComponent("pack.json")
        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            throw PackError.manifestMissing(directory.path)
        }
        if let size = try? manifestURL.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > limits.maxManifestBytes {
            throw PackError.manifestTooLarge(manifestURL.path)
        }
        let manifest: PackManifest
        do {
            manifest = try JSONDecoder().decode(PackManifest.self, from: Data(contentsOf: manifestURL))
        } catch {
            throw PackError.invalidManifest(ConfigStore.describe(error))
        }
        try validate(manifest)

        var specs = manifest.states
        for (name, files) in try discoverGIFs(in: directory) where specs[name] == nil {
            specs[name] = StateSpec(gifs: files.map { GIFSpec(file: $0) })
        }
        guard specs.count <= limits.maxStates else { throw PackError.tooMany("states") }

        var states: [String: ResolvedState] = [:]
        var gifCount = 0
        for (name, spec) in specs {
            guard let state = MascotState(name) else {
                throw PackError.invalidManifest("'\(name)' is not a valid state name (lowercase letters, digits, '-' and '_')")
            }
            guard !spec.gifs.isEmpty else { throw PackError.invalidManifest("state '\(name)' has no gifs") }
            gifCount += spec.gifs.count
            guard gifCount <= limits.maxGIFs else { throw PackError.tooMany("GIFs (max \(limits.maxGIFs))") }
            let gifs = try spec.gifs.map { gif in
                ResolvedGIF(url: try Self.resolve(gif.file, in: directory, maxBytes: limits.maxGIFBytes),
                            offsetY: gif.offsetY, scale: gif.scale)
            }
            let defaults = Self.defaultMotion(for: state)
            let motion = spec.motion ?? defaults.0
            states[name] = ResolvedState(
                state: state,
                gifs: gifs,
                motion: motion,
                speed: spec.speed ?? (motion == .walk ? max(defaults.1, 18) : 0),
                position: spec.position ?? .current,
                duration: spec.duration
            )
        }
        guard states[MascotState.idle.name] != nil else { throw PackError.noIdle }
        return Pack(id: id, directory: directory, isBuiltIn: isBuiltIn, manifest: manifest, states: states)
    }

    func validate(_ m: PackManifest) throws {
        func check(_ ok: Bool, _ message: String) throws {
            if !ok { throw PackError.invalidManifest(message) }
        }
        try check(m.schemaVersion == PackManifest.currentSchemaVersion, "unsupported schemaVersion \(m.schemaVersion) (expected \(PackManifest.currentSchemaVersion))")
        try check((1...64).contains(m.name.count), "name must have 1 to 64 characters")
        try check((1...64).contains(m.author.count), "author must have 1 to 64 characters")
        try check((1...64).contains(m.license.count), "license must have 1 to 64 characters (an SPDX id such as CC-BY-4.0)")
        try check((m.description?.count ?? 0) <= 280, "description must have at most 280 characters")
        for (name, spec) in m.states {
            for gif in spec.gifs {
                try check((-30...30).contains(gif.offsetY), "\(name): offsetY must be between -30 and 30")
                try check((0.1...2).contains(gif.scale), "\(name): scale must be between 0.1 and 2")
            }
            if let speed = spec.speed { try check((0...300).contains(speed), "\(name): speed must be between 0 and 300") }
            if let duration = spec.duration { try check((0.1...600).contains(duration), "\(name): duration must be between 0.1 and 600 seconds") }
        }
    }

    /// GIFs in the pack folder named after a state: `idle.gif`, `idle-2.gif`, `idle_3.gif`.
    func discoverGIFs(in directory: URL) throws -> [String: [String]] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        var found: [String: [String]] = [:]
        for file in names.sorted() where file.lowercased().hasSuffix(".gif") {
            var stem = String(file.dropLast(4)).lowercased()
            if let separator = stem.lastIndex(where: { $0 == "-" || $0 == "_" }),
               !stem[stem.index(after: separator)...].isEmpty,
               stem[stem.index(after: separator)...].allSatisfy(\.isNumber) {
                stem = String(stem[..<separator])
            }
            guard MascotState.isValidName(stem) else { continue }
            found[stem, default: []].append(file)
        }
        return found
    }

    /// Resolves a manifest path safely. Throws unless it is a GIF inside `directory`.
    public static func resolve(_ relative: String, in directory: URL, maxBytes: Int) throws -> URL {
        let components = relative.split(separator: "/", omittingEmptySubsequences: false)
        guard !relative.isEmpty, relative.count <= 255,
              !relative.hasPrefix("/"), !relative.hasPrefix("~"),
              !relative.contains("\\"), !relative.contains("\0"),
              components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }),
              relative.lowercased().hasSuffix(".gif") else {
            throw PackError.invalidPath(relative)
        }
        let root = directory.resolvingSymlinksInPath().standardizedFileURL
        let candidate = root.appendingPathComponent(relative).resolvingSymlinksInPath().standardizedFileURL
        guard candidate.path.hasPrefix(root.path + "/") else { throw PackError.invalidPath(relative) }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            throw PackError.fileMissing(relative)
        }
        let size = (try? candidate.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= maxBytes else { throw PackError.fileTooLarge(relative) }
        guard let handle = try? FileHandle(forReadingFrom: candidate) else { throw PackError.fileMissing(relative) }
        defer { try? handle.close() }
        let magic = handle.readData(ofLength: 6)
        guard magic == Data("GIF87a".utf8) || magic == Data("GIF89a".utf8) else { throw PackError.notGIF(relative) }
        return candidate
    }

    // MARK: Discovery

    public struct Discovery {
        public var packs: [Pack]
        public var failures: [(directory: URL, error: Error)]

        public init(packs: [Pack], failures: [(directory: URL, error: Error)]) {
            self.packs = packs
            self.failures = failures
        }

        public func pack(id: String) -> Pack? { packs.first { $0.id == id } }
    }

    /// Loads every pack under the given roots. A user pack with the same id as a
    /// built-in pack replaces it. Folders starting with `.` or `_` are skipped.
    public func discover(builtIn: [URL], user: [URL]) -> Discovery {
        var byID: [String: Pack] = [:]
        var failures: [(URL, Error)] = []
        let roots = builtIn.map { ($0, true) } + user.map { ($0, false) }
        for (root, isBuiltIn) in roots {
            let entries = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
            for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let name = entry.lastPathComponent
                guard !name.hasPrefix("."), !name.hasPrefix("_"),
                      (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
                do {
                    let pack = try load(directory: entry, isBuiltIn: isBuiltIn)
                    byID[pack.id] = pack
                } catch {
                    failures.append((entry, error))
                }
            }
        }
        return Discovery(packs: byID.values.sorted { $0.id < $1.id }, failures: failures)
    }
}
