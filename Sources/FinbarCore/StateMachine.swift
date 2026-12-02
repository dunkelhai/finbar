import Foundation

/// Timing and priority rules for the state machine.
public struct StateRules: Equatable, Sendable {
    /// States that end on their own, in seconds (for example `happy` → `idle` after 3 s).
    public var durations: [String: TimeInterval]
    /// A lasting state (`working`, `thinking`, `waiting`…) with no news for this long falls back to `idle`.
    /// This protects against a crashed agent leaving the mascot "working" forever.
    public var staleAfter: TimeInterval
    /// With no events at all for this long, `idle` becomes `sleeping`.
    public var sleepAfter: TimeInterval
    /// When several sessions disagree, the state listed first wins.
    /// States not listed rank right after `working`.
    public var priority: [String]

    public static let defaultPriority = ["error", "waiting", "working", "thinking", "happy", "idle", "sleeping"]

    public static let `default` = StateRules(
        durations: ["happy": 3, "error": 5],
        staleAfter: 10 * 60,
        sleepAfter: 30 * 60,
        priority: defaultPriority
    )

    public init(durations: [String: TimeInterval], staleAfter: TimeInterval, sleepAfter: TimeInterval, priority: [String]) {
        self.durations = durations
        self.staleAfter = staleAfter
        self.sleepAfter = sleepAfter
        self.priority = priority
    }

    /// Lower is more important.
    func rank(_ state: MascotState) -> Int {
        if let index = priority.firstIndex(of: state.name) { return index * 2 }
        let working = priority.firstIndex(of: MascotState.working.name) ?? 0
        return working * 2 + 1
    }
}

/// Decides which state the mascot shows.
///
/// Every session (for example each Claude Code window) has its own state; the mascot
/// shows the most important one. Time is passed in explicitly so the logic is testable.
public final class StateMachine {
    /// Session key used for events that carry no session id.
    public static let globalSession = "_global"
    public static let maxSessions = 32

    public private(set) var rules: StateRules

    private struct Entry {
        var state: MascotState
        var since: Date
    }

    private var sessions: [String: Entry] = [:]
    private var lastEventAt: Date

    public init(rules: StateRules = .default, now: Date = Date()) {
        self.rules = rules
        self.lastEventAt = now
    }

    public func update(rules: StateRules) {
        self.rules = rules
    }

    public var sessionCount: Int { sessions.count }

    /// Records that `session` is now in `state`.
    public func apply(_ state: MascotState, session: String?, at now: Date) {
        lastEventAt = now
        let key = session ?? Self.globalSession
        sessions[key] = Entry(state: state, since: now)
        evictIfNeeded()
    }

    /// Forgets a session (for example when Claude Code exits).
    public func endSession(_ session: String?, at now: Date) {
        lastEventAt = now
        sessions.removeValue(forKey: session ?? Self.globalSession)
    }

    /// Forgets every session and wakes up.
    public func reset(at now: Date) {
        sessions.removeAll()
        lastEventAt = now
    }

    /// The state to show at `now`.
    public func current(at now: Date) -> MascotState {
        var best: MascotState?
        for entry in sessions.values {
            let state = effective(entry, at: now)
            if state == .idle { continue }
            if let current = best, rules.rank(current) <= rules.rank(state) { continue }
            best = state
        }
        if let best { return best }
        if now.timeIntervalSince(lastEventAt) >= rules.sleepAfter { return .sleeping }
        return .idle
    }

    private func effective(_ entry: Entry, at now: Date) -> MascotState {
        let age = now.timeIntervalSince(entry.since)
        if let duration = rules.durations[entry.state.name] {
            return age < duration ? entry.state : .idle
        }
        if entry.state == .idle || entry.state == .sleeping { return entry.state }
        return age < rules.staleAfter ? entry.state : .idle
    }

    private func evictIfNeeded() {
        while sessions.count > Self.maxSessions {
            guard let oldest = sessions.min(by: { $0.value.since < $1.value.since })?.key else { return }
            sessions.removeValue(forKey: oldest)
        }
    }
}
