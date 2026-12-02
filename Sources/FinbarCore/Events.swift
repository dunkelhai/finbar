import Foundation

/// Something that happened, reported by an event source.
///
/// Only the minimum is kept: the event name, an optional tool name and an opaque
/// session id. Prompt text, file contents and tool output are never stored.
public struct MascotEvent: Equatable, Sendable {
    /// Which source produced it, such as `claude-code`, `generic` or `demo`.
    public var source: String
    /// The event name, such as `PreToolUse` or `build_failed`.
    public var name: String
    /// The tool involved, such as `Bash`, when the source reports one.
    public var tool: String?
    /// An opaque id so parallel sessions do not overwrite each other.
    public var session: String?
    /// A state requested directly (generic source, demo, `finbar send`).
    public var explicitState: MascotState?

    public init(source: String, name: String, tool: String? = nil, session: String? = nil, explicitState: MascotState? = nil) {
        self.source = source
        self.name = name
        self.tool = tool
        self.session = session
        self.explicitState = explicitState
    }
}

/// Anything that produces events: the local HTTP server, the demo loop, or a
/// future source (a file watcher, a socket, a CI poller…).
///
/// Sources call `emit` on any thread; the app hops to the main thread itself.
public protocol EventSource: AnyObject {
    var id: String { get }
    func start(emit: @escaping (MascotEvent) -> Void) throws
    func stop()
}

/// Turns the JSON body of `POST /event` into an event.
///
/// The HTTP server picks a decoder from the `X-Finbar-Source` header
/// (default `claude-code`). To support a new tool, add a decoder and a default
/// mapping table in `EventMapper.defaultTable`.
public protocol PayloadDecoder {
    var sourceID: String { get }
    func decode(_ body: Data) -> MascotEvent?
}

enum FieldSanitizer {
    /// Keeps a short identifier made of safe characters, or returns nil.
    static func identifier(_ value: String?, maxLength: Int = 64) -> String? {
        guard let value, !value.isEmpty, value.count <= maxLength else { return nil }
        let allowed = value.unicodeScalars.allSatisfy {
            ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0)
                || $0 == "_" || $0 == "-" || $0 == "." || $0 == ":"
        }
        return allowed ? value : nil
    }
}

/// Claude Code hooks: reads only `hook_event_name`, `tool_name` and `session_id`.
public struct ClaudeCodeDecoder: PayloadDecoder {
    public let sourceID = "claude-code"

    public init() {}

    private struct Payload: Decodable {
        let hook_event_name: String?
        let tool_name: String?
        let session_id: String?
    }

    public func decode(_ body: Data) -> MascotEvent? {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: body),
              let name = FieldSanitizer.identifier(payload.hook_event_name) else { return nil }
        return MascotEvent(
            source: sourceID,
            name: name,
            tool: FieldSanitizer.identifier(payload.tool_name, maxLength: 128),
            session: FieldSanitizer.identifier(payload.session_id, maxLength: 128)
        )
    }
}

/// A tiny format for scripts, CI jobs and other tools:
/// `{"state": "happy"}` or `{"event": "build_failed", "session": "ci"}`.
public struct GenericDecoder: PayloadDecoder {
    public let sourceID = "generic"

    public init() {}

    private struct Payload: Decodable {
        let event: String?
        let state: String?
        let session: String?
    }

    public func decode(_ body: Data) -> MascotEvent? {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: body) else { return nil }
        let state = payload.state.flatMap(MascotState.init)
        let event = FieldSanitizer.identifier(payload.event)
        if payload.state != nil && state == nil { return nil }
        guard state != nil || event != nil else { return nil }
        return MascotEvent(
            source: sourceID,
            name: event ?? "state",
            session: FieldSanitizer.identifier(payload.session, maxLength: 128),
            explicitState: state
        )
    }
}

/// What to do with an event.
public enum EventAction: Equatable {
    case state(MascotState)
    case endSession
    case ignore
}

/// Maps events to states using the `events` table of the config.
///
/// Keys are `"EventName"` or `"EventName:ToolName"` (the more specific one wins).
/// Values are a state name, `"@end"` (forget the session) or `"@ignore"`.
public struct EventMapper: Equatable {
    public static let endSession = "@end"
    public static let ignore = "@ignore"

    public var table: [String: [String: String]]

    public init(table: [String: [String: String]]) {
        self.table = table
    }

    public static let defaultTable: [String: [String: String]] = [
        "claude-code": [
            "SessionStart": "idle",
            "UserPromptSubmit": "thinking",
            "PreToolUse": "working",
            "PostToolUse": "working",
            "PostToolUseFailure": "error",
            "PermissionRequest": "waiting",
            "Notification": "waiting",
            "Stop": "happy",
            "PreCompact": "thinking",
            "SessionEnd": endSession,
        ],
        "generic": [:],
    ]

    public func action(for event: MascotEvent) -> EventAction {
        if let state = event.explicitState { return .state(state) }
        guard let map = table[event.source] else { return .ignore }
        var value: String?
        if let tool = event.tool { value = map["\(event.name):\(tool)"] }
        if value == nil { value = map[event.name] }
        guard let value else { return .ignore }
        switch value {
        case Self.endSession: return .endSession
        case Self.ignore: return .ignore
        default: return MascotState(value).map(EventAction.state) ?? .ignore
        }
    }
}
