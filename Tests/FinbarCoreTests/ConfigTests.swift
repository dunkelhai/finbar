#if canImport(XCTest)
import XCTest
@testable import FinbarCore

final class ConfigTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("finbar-config-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testCreatesDefaultConfigWithPrivatePermissions() throws {
        let store = ConfigStore(paths: AppPaths(supportDirectory: dir))
        let config = try store.loadOrCreate()
        XCTAssertEqual(config.port, FinbarInfo.defaultPort)
        XCTAssertEqual(config.token.count, 48)
        let perms = try FileManager.default.attributesOfItem(atPath: store.paths.configFile.path)[.posixPermissions] as? Int
        XCTAssertEqual(perms, 0o600)
        // Loading again keeps the same token.
        XCTAssertEqual(try store.loadOrCreate().token, config.token)
    }

    func testPartialConfigUsesDefaults() throws {
        let json = #"{"pack":"mine","token":"0123456789abcdef0123","stage":{"width":400}}"#
        let config = try JSONDecoder().decode(FinbarConfig.self, from: Data(json.utf8))
        XCTAssertEqual(config.pack, "mine")
        XCTAssertEqual(config.stage.width, 400)
        XCTAssertTrue(config.stage.showControlStrip)
        XCTAssertEqual(config.timers.happySeconds, 3)
        XCTAssertEqual(config.events["claude-code"]?["Stop"], "happy")
    }

    func testValidationCatchesProblems() {
        var config = FinbarConfig()
        config.token = "short"
        config.port = 80
        config.events = ["claude-code": ["Stop": "Not A State"]]
        let problems = config.validate()
        XCTAssertEqual(problems.count, 3)
    }

    func testInvalidConfigFileReportsPath() throws {
        let store = ConfigStore(paths: AppPaths(supportDirectory: dir))
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(#"{"port":"oops"}"#.utf8).write(to: store.paths.configFile)
        XCTAssertThrowsError(try store.load()) { error in
            XCTAssertTrue(String(describing: error).contains("port"))
        }
    }

    func testStateRulesFromConfig() {
        var config = FinbarConfig()
        config.timers.happySeconds = 7
        let rules = config.stateRules(packDurations: ["dance": 2, "happy": 99])
        XCTAssertEqual(rules.durations["happy"], 7)
        XCTAssertEqual(rules.durations["dance"], 2)
        XCTAssertEqual(rules.sleepAfter, 30 * 60)
    }
}
#endif
