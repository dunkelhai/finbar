#if canImport(XCTest)
import XCTest
@testable import FinbarCore

final class StateMachineTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func testStartsIdle() {
        let machine = StateMachine(now: t0)
        XCTAssertEqual(machine.current(at: t0), .idle)
    }

    func testHappyReturnsToIdleAfterDuration() {
        let machine = StateMachine(now: t0)
        machine.apply(.happy, session: "a", at: t0)
        XCTAssertEqual(machine.current(at: t0 + 2.9), .happy)
        XCTAssertEqual(machine.current(at: t0 + 3.1), .idle)
    }

    func testSleepsAfterInactivity() {
        let machine = StateMachine(now: t0)
        XCTAssertEqual(machine.current(at: t0 + 29 * 60), .idle)
        XCTAssertEqual(machine.current(at: t0 + 30 * 60), .sleeping)
        machine.apply(.thinking, session: "a", at: t0 + 31 * 60)
        XCTAssertEqual(machine.current(at: t0 + 31 * 60), .thinking)
    }

    func testStaleWorkingFallsBackToIdle() {
        let machine = StateMachine(now: t0)
        machine.apply(.working, session: "a", at: t0)
        XCTAssertEqual(machine.current(at: t0 + 9 * 60), .working)
        XCTAssertEqual(machine.current(at: t0 + 10 * 60 + 1), .idle)
    }

    func testPriorityAcrossSessions() {
        let machine = StateMachine(now: t0)
        machine.apply(.working, session: "a", at: t0)
        machine.apply(.waiting, session: "b", at: t0)
        XCTAssertEqual(machine.current(at: t0 + 1), .waiting)
        machine.apply(.thinking, session: "b", at: t0 + 2)
        XCTAssertEqual(machine.current(at: t0 + 2), .working)
        machine.apply(.error, session: "c", at: t0 + 3)
        XCTAssertEqual(machine.current(at: t0 + 3), .error)
        XCTAssertEqual(machine.current(at: t0 + 9), .working)
    }

    func testEndSessionForgetsIt() {
        let machine = StateMachine(now: t0)
        machine.apply(.working, session: "a", at: t0)
        machine.endSession("a", at: t0 + 1)
        XCTAssertEqual(machine.current(at: t0 + 1), .idle)
        XCTAssertEqual(machine.sessionCount, 0)
    }

    func testCustomStateRanksAfterWorking() {
        let machine = StateMachine(now: t0)
        let coding = MascotState("coding")!
        machine.apply(coding, session: "a", at: t0)
        machine.apply(.thinking, session: "b", at: t0)
        XCTAssertEqual(machine.current(at: t0), coding)
        machine.apply(.working, session: "c", at: t0)
        XCTAssertEqual(machine.current(at: t0), .working)
    }

    func testCustomDurationFromRules() {
        var rules = StateRules.default
        rules.durations["dance"] = 2
        let machine = StateMachine(rules: rules, now: t0)
        machine.apply(MascotState("dance")!, session: nil, at: t0)
        XCTAssertEqual(machine.current(at: t0 + 1), MascotState("dance"))
        XCTAssertEqual(machine.current(at: t0 + 2.5), .idle)
    }

    func testSessionLimitEvictsOldest() {
        let machine = StateMachine(now: t0)
        for i in 0..<(StateMachine.maxSessions + 5) {
            machine.apply(.working, session: "s\(i)", at: t0 + Double(i))
        }
        XCTAssertEqual(machine.sessionCount, StateMachine.maxSessions)
    }

    func testStateNameValidation() {
        XCTAssertNotNil(MascotState("coding"))
        XCTAssertNotNil(MascotState("build-ok_2"))
        XCTAssertNil(MascotState(""))
        XCTAssertNil(MascotState("Idle"))
        XCTAssertNil(MascotState("2fast"))
        XCTAssertNil(MascotState("../idle"))
        XCTAssertNil(MascotState(String(repeating: "a", count: 33)))
    }
}
#endif
