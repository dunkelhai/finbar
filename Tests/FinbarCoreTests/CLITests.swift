#if canImport(XCTest)
import XCTest
@testable import FinbarCore

final class CLITests: XCTestCase {
    func testNoArgumentsRunsTheApp() throws {
        XCTAssertEqual(try CLI.parse([]), .run(RunOptions()))
    }

    func testRunOptions() throws {
        var expected = RunOptions()
        expected.demo = true
        expected.verbose = true
        expected.packsDir = "Packs"
        expected.pack = "mine"
        XCTAssertEqual(try CLI.parse(["--demo", "-v", "--packs-dir", "Packs", "--pack", "mine"]), .run(expected))
        XCTAssertThrowsError(try CLI.parse(["--pack"]))
        XCTAssertThrowsError(try CLI.parse(["--nope"]))
    }

    func testCommands() throws {
        XCTAssertEqual(try CLI.parse(["send", "happy"]), .send(state: "happy"))
        XCTAssertThrowsError(try CLI.parse(["send", "Happy!"]))
        XCTAssertEqual(try CLI.parse(["hooks", "install", "--dry-run"]), .hooks(.install, dryRun: true))
        XCTAssertEqual(try CLI.parse(["hooks", "status"]), .hooks(.status, dryRun: false))
        XCTAssertThrowsError(try CLI.parse(["hooks", "explode"]))
        XCTAssertEqual(try CLI.parse(["pack", "list"]), .packList)
        XCTAssertEqual(try CLI.parse(["pack", "use", "mine"]), .packUse("mine"))
        XCTAssertEqual(try CLI.parse(["pack", "new", "my-pack"]), .packNew("my-pack", dir: nil))
        XCTAssertEqual(try CLI.parse(["pack", "new", "my-pack", "--dir", "my-packs"]), .packNew("my-pack", dir: "my-packs"))
        XCTAssertThrowsError(try CLI.parse(["pack", "new", "my pack"]))
        XCTAssertEqual(try CLI.parse(["pack", "install", "dir", "--force"]), .packInstall("dir", force: true))
        XCTAssertEqual(try CLI.parse(["config", "path"]), .configPath)
        XCTAssertEqual(try CLI.parse(["--version"]), .version)
        XCTAssertThrowsError(try CLI.parse(["dance"]))
    }

    func testTouchBarModels() {
        XCTAssertTrue(TouchBarSupport.hasTouchBar(model: "MacBookPro16,1"))
        XCTAssertTrue(TouchBarSupport.hasTouchBar(model: "MacBookPro17,1"))
        XCTAssertFalse(TouchBarSupport.hasTouchBar(model: "MacBookPro18,3"))
        XCTAssertFalse(TouchBarSupport.hasTouchBar(model: "MacBookAir10,1"))
    }

    func testDemoOrderIncludesCustomStates() {
        let order = DemoEventSource.order(packStates: ["idle", "coding", "happy", "BAD"])
        XCTAssertEqual(order.first, .idle)
        XCTAssertEqual(order.last, MascotState("coding"))
        XCTAssertEqual(order.count, 8)
    }
}
#endif
