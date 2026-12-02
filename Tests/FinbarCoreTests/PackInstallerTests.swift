#if canImport(XCTest)
import XCTest
@testable import FinbarCore

final class PackInstallerTests: XCTestCase {
    var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("finbar-install-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testInstallCopiesOnlyPackFiles() throws {
        let source = root.appendingPathComponent("src/mine")
        try FileManager.default.createDirectory(at: source.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try Data(#"{"name":"Mine","author":"A","license":"CC0-1.0","states":{"happy":{"gifs":["sub/yay.gif"]}}}"#.utf8)
            .write(to: source.appendingPathComponent("pack.json"))
        try TestGIF.write(to: source.appendingPathComponent("idle.gif"))
        try TestGIF.write(to: source.appendingPathComponent("sub/yay.gif"))
        try Data("CC0".utf8).write(to: source.appendingPathComponent("LICENSE.txt"))
        try Data("secret".utf8).write(to: source.appendingPathComponent("notes.txt"))

        let pack = try PackLoader().load(directory: source)
        let destination = root.appendingPathComponent("packs")
        let installed = try PackInstaller.install(pack, into: destination, force: false)
        let files = try FileManager.default.subpathsOfDirectory(atPath: installed.path).sorted()
        XCTAssertEqual(files, ["LICENSE.txt", "idle.gif", "pack.json", "sub", "sub/yay.gif"])
        XCTAssertNoThrow(try PackLoader().load(directory: installed))

        XCTAssertThrowsError(try PackInstaller.install(pack, into: destination, force: false))
        XCTAssertNoThrow(try PackInstaller.install(pack, into: destination, force: true))
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: destination.path)
        XCTAssertEqual(leftovers, ["mine"])
    }

    func testTemplateBecomesValidOnceIdleIsAdded() throws {
        let folder = try PackInstaller.createTemplate(id: "starter", in: root)
        XCTAssertThrowsError(try PackLoader().load(directory: folder)) { XCTAssertEqual($0 as? PackError, .noIdle) }
        try TestGIF.write(to: folder.appendingPathComponent("idle.gif"))
        try TestGIF.write(to: folder.appendingPathComponent("dance.gif"))
        let pack = try PackLoader().load(directory: folder)
        XCTAssertEqual(pack.stateNames, ["dance", "idle"])
        XCTAssertThrowsError(try PackInstaller.createTemplate(id: "starter", in: root))
    }
}
#endif
