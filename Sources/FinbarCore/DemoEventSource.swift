import Foundation

/// Cycles through states on a timer, so you can see every animation on the
/// Touch Bar without any agent running (`finbar --demo`).
public final class DemoEventSource: EventSource {
    public let id = "demo"
    public let states: [MascotState]
    public let interval: TimeInterval
    private var timer: DispatchSourceTimer?
    private var index = 0

    public init(states: [MascotState], interval: TimeInterval = 4) {
        self.states = states.isEmpty ? [.idle] : states
        self.interval = interval
    }

    /// Built-in states in a natural order, then any custom states of the pack.
    public static func order(packStates: [String]) -> [MascotState] {
        let builtIn: [MascotState] = [.idle, .thinking, .working, .happy, .waiting, .error, .sleeping]
        let custom = packStates.compactMap(MascotState.init).filter { !$0.isBuiltIn }.sorted()
        return builtIn + custom
    }

    public func start(emit: @escaping (MascotEvent) -> Void) throws {
        stop()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: interval)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let state = self.states[self.index % self.states.count]
            self.index += 1
            emit(MascotEvent(source: self.id, name: "demo", explicitState: state))
        }
        timer.resume()
        self.timer = timer
    }

    public func stop() {
        timer?.cancel()
        timer = nil
    }
}
