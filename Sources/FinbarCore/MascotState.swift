import Foundation

/// A mascot state, such as `idle` or `working`.
///
/// The seven built-in states have default behavior (timers, priority), but a pack
/// may define its own states (for example `coding`) and the config can map events
/// to them. Names are lowercase ASCII: `[a-z][a-z0-9_-]{0,31}`.
public struct MascotState: Hashable, Codable, CustomStringConvertible, Sendable, Comparable {
    public let name: String

    public init?(_ name: String) {
        guard Self.isValidName(name) else { return nil }
        self.name = name
    }

    private init(unchecked name: String) {
        self.name = name
    }

    public static let idle = MascotState(unchecked: "idle")
    public static let thinking = MascotState(unchecked: "thinking")
    public static let working = MascotState(unchecked: "working")
    public static let happy = MascotState(unchecked: "happy")
    public static let error = MascotState(unchecked: "error")
    public static let waiting = MascotState(unchecked: "waiting")
    public static let sleeping = MascotState(unchecked: "sleeping")

    public static let builtIn: [MascotState] = [.idle, .thinking, .working, .happy, .error, .waiting, .sleeping]

    public var isBuiltIn: Bool { Self.builtIn.contains(self) }

    public static func isValidName(_ name: String) -> Bool {
        let scalars = Array(name.unicodeScalars)
        guard (1...32).contains(scalars.count), let first = scalars.first,
              ("a"..."z").contains(first) else { return false }
        return scalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "_" || $0 == "-" }
    }

    public var description: String { name }

    public static func < (lhs: MascotState, rhs: MascotState) -> Bool { lhs.name < rhs.name }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard Self.isValidName(raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid state name '\(raw)'")
        }
        self.name = raw
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(name)
    }
}
