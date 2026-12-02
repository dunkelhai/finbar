import Foundation

/// How the mascot moves while a state is shown.
public enum Motion: String, Codable, Equatable, Sendable {
    /// Walk (or swim) from one side of the stage to the other, turning at the edges.
    case walk
    /// Stand still.
    case stay
}

/// Where the mascot stands for a `stay` state.
public enum StagePosition: String, Codable, Equatable, Sendable {
    case left, center, right
    /// Wherever it already is.
    case current
}

/// Which way the art in the GIFs faces.
public enum Facing: String, Codable, Equatable, Sendable {
    case right, left
}

/// One GIF of a state. In `pack.json` it can be a plain string (`"idle.gif"`)
/// or an object (`{"file": "idle.gif", "offsetY": -2, "scale": 0.9}`).
public struct GIFSpec: Codable, Equatable, Sendable {
    public var file: String
    /// Vertical nudge in points; positive moves up.
    public var offsetY: Double
    /// 1 = as tall as the Touch Bar (30 pt).
    public var scale: Double

    public init(file: String, offsetY: Double = 0, scale: Double = 1) {
        self.file = file
        self.offsetY = offsetY
        self.scale = scale
    }

    private enum CodingKeys: String, CodingKey { case file, offsetY, scale }

    public init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(), let file = try? single.decode(String.self) {
            self.init(file: file)
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            file: try c.decode(String.self, forKey: .file),
            offsetY: try c.decodeIfPresent(Double.self, forKey: .offsetY) ?? 0,
            scale: try c.decodeIfPresent(Double.self, forKey: .scale) ?? 1
        )
    }
}

/// The settings of one state in `pack.json`.
public struct StateSpec: Codable, Equatable, Sendable {
    /// One is picked at random each time the state starts.
    public var gifs: [GIFSpec]
    public var motion: Motion?
    /// Walking speed in points per second.
    public var speed: Double?
    public var position: StagePosition?
    /// For custom states: return to idle after this many seconds.
    public var duration: Double?

    public init(gifs: [GIFSpec], motion: Motion? = nil, speed: Double? = nil, position: StagePosition? = nil, duration: Double? = nil) {
        self.gifs = gifs
        self.motion = motion
        self.speed = speed
        self.position = position
        self.duration = duration
    }
}

/// The contents of `pack.json`.
public struct PackManifest: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var name: String
    public var author: String
    /// License of the art, preferably an SPDX id such as `CC-BY-4.0` or `CC0-1.0`.
    public var license: String
    public var description: String?
    /// Pixel art is scaled with nearest-neighbor (crisp); other art is smoothed.
    public var pixelArt: Bool
    public var facing: Facing
    /// Optional: states not listed here are discovered from file names
    /// (`idle.gif`, `working-2.gif`, `coding.gif`…).
    public var states: [String: StateSpec]

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, name, author, license, description, pixelArt, facing, states
    }

    public init(name: String, author: String, license: String, description: String? = nil, pixelArt: Bool = false, facing: Facing = .right, states: [String: StateSpec] = [:]) {
        self.schemaVersion = Self.currentSchemaVersion
        self.name = name
        self.author = author
        self.license = license
        self.description = description
        self.pixelArt = pixelArt
        self.facing = facing
        self.states = states
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
        name = try c.decode(String.self, forKey: .name)
        author = try c.decode(String.self, forKey: .author)
        license = try c.decode(String.self, forKey: .license)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        pixelArt = try c.decodeIfPresent(Bool.self, forKey: .pixelArt) ?? false
        facing = try c.decodeIfPresent(Facing.self, forKey: .facing) ?? .right
        states = try c.decodeIfPresent([String: StateSpec].self, forKey: .states) ?? [:]
    }
}
