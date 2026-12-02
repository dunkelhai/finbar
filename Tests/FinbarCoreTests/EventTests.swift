#if canImport(XCTest)
import XCTest
@testable import FinbarCore

final class EventTests: XCTestCase {
    func testClaudeCodeDecoderKeepsOnlyNeededFields() throws {
        let body = """
        {"hook_event_name":"PreToolUse","tool_name":"Bash","session_id":"abc-123",
         "prompt":"my secret prompt","tool_input":{"command":"rm -rf /"},"cwd":"/Users/me"}
        """
        let event = try XCTUnwrap(ClaudeCodeDecoder().decode(Data(body.utf8)))
        XCTAssertEqual(event, MascotEvent(source: "claude-code", name: "PreToolUse", tool: "Bash", session: "abc-123"))
    }

    func testClaudeCodeDecoderRejectsGarbage() {
        let decoder = ClaudeCodeDecoder()
        XCTAssertNil(decoder.decode(Data("not json".utf8)))
        XCTAssertNil(decoder.decode(Data("{}".utf8)))
        XCTAssertNil(decoder.decode(Data(#"{"hook_event_name":"Pre Tool <script>"}"#.utf8)))
        XCTAssertNil(decoder.decode(Data(#"{"hook_event_name":42}"#.utf8)))
    }

    func testClaudeCodeDecoderDropsUnsafeOptionalFields() throws {
        let event = try XCTUnwrap(ClaudeCodeDecoder().decode(Data(#"{"hook_event_name":"Stop","tool_name":"a b"}"#.utf8)))
        XCTAssertEqual(event.name, "Stop")
        XCTAssertNil(event.tool)
    }

    func testGenericDecoder() throws {
        let decoder = GenericDecoder()
        let state = try XCTUnwrap(decoder.decode(Data(#"{"state":"happy"}"#.utf8)))
        XCTAssertEqual(state.explicitState, .happy)
        let event = try XCTUnwrap(decoder.decode(Data(#"{"event":"build_failed","session":"ci"}"#.utf8)))
        XCTAssertEqual(event.name, "build_failed")
        XCTAssertEqual(event.session, "ci")
        XCTAssertNil(decoder.decode(Data(#"{"state":"NOT VALID"}"#.utf8)))
        XCTAssertNil(decoder.decode(Data(#"{}"#.utf8)))
    }

    func testDefaultMapping() {
        let mapper = EventMapper(table: EventMapper.defaultTable)
        func action(_ name: String, tool: String? = nil) -> EventAction {
            mapper.action(for: MascotEvent(source: "claude-code", name: name, tool: tool))
        }
        XCTAssertEqual(action("UserPromptSubmit"), .state(.thinking))
        XCTAssertEqual(action("PreToolUse", tool: "Bash"), .state(.working))
        XCTAssertEqual(action("PostToolUseFailure"), .state(.error))
        XCTAssertEqual(action("Notification"), .state(.waiting))
        XCTAssertEqual(action("Stop"), .state(.happy))
        XCTAssertEqual(action("SessionEnd"), .endSession)
        XCTAssertEqual(action("SomethingNew"), .ignore)
    }

    func testToolSpecificMappingWins() {
        var table = EventMapper.defaultTable
        table["claude-code"]?["PreToolUse:Edit"] = "coding"
        table["claude-code"]?["PreToolUse:Read"] = EventMapper.ignore
        let mapper = EventMapper(table: table)
        XCTAssertEqual(mapper.action(for: MascotEvent(source: "claude-code", name: "PreToolUse", tool: "Edit")), .state(MascotState("coding")!))
        XCTAssertEqual(mapper.action(for: MascotEvent(source: "claude-code", name: "PreToolUse", tool: "Read")), .ignore)
        XCTAssertEqual(mapper.action(for: MascotEvent(source: "claude-code", name: "PreToolUse", tool: "Bash")), .state(.working))
    }

    func testExplicitStateBypassesTable() {
        let mapper = EventMapper(table: [:])
        XCTAssertEqual(mapper.action(for: MascotEvent(source: "unknown", name: "x", explicitState: .sleeping)), .state(.sleeping))
        XCTAssertEqual(mapper.action(for: MascotEvent(source: "unknown", name: "x")), .ignore)
    }
}
#endif
