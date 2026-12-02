#if canImport(XCTest)
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import FinbarCore

enum TestGIF {
    /// Writes a small animated GIF with `frames` frames of `width`×`height` pixels.
    static func write(to url: URL, frames: Int = 2, width: Int = 8, height: Int = 6, delay: Double = 0.1) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames, nil) else {
            throw NSError(domain: "TestGIF", code: 1)
        }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        for i in 0..<frames {
            let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.setFillColor(CGColor(red: CGFloat(i % 2), green: 0.5, blue: 0.2, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            let props = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary
            CGImageDestinationAddImage(destination, ctx.makeImage()!, props)
        }
        guard CGImageDestinationFinalize(destination) else { throw NSError(domain: "TestGIF", code: 2) }
    }
}

final class PackTests: XCTestCase {
    var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("finbar-packs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    @discardableResult
    func makePack(_ id: String, manifest: String, gifs: [String], in base: URL? = nil) throws -> URL {
        let dir = (base ?? root).appendingPathComponent(id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(manifest.utf8).write(to: dir.appendingPathComponent("pack.json"))
        for gif in gifs {
            let url = dir.appendingPathComponent(gif)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try TestGIF.write(to: url)
        }
        return dir
    }

    let basic = #"{"name":"Test","author":"Me","license":"CC0-1.0"}"#

    func testDiscoversStatesFromFileNames() throws {
        let dir = try makePack("basic", manifest: basic, gifs: ["idle.gif", "working-1.gif", "working-2.gif", "Happy.GIF", "coding.gif", "notes.txt.gif"])
        let pack = try PackLoader().load(directory: dir)
        XCTAssertEqual(pack.stateNames, ["coding", "happy", "idle", "working"])
        XCTAssertEqual(pack.states["working"]?.gifs.count, 2)
        XCTAssertEqual(pack.states["idle"]?.motion, .walk)
        XCTAssertEqual(pack.states["happy"]?.motion, .stay)
    }

    func testMissingStateFallsBackToIdle() throws {
        let dir = try makePack("fallback", manifest: basic, gifs: ["idle.gif"])
        let pack = try PackLoader().load(directory: dir)
        XCTAssertEqual(pack.resolved(.error).state, .idle)
    }

    func testExplicitStatesWithOptions() throws {
        let manifest = """
        {"name":"X","author":"Y","license":"MIT","pixelArt":true,"facing":"left",
         "states":{"idle":{"gifs":["a/idle.gif",{"file":"b.gif","offsetY":-2,"scale":0.8}],"motion":"stay","position":"center"},
                   "dance":{"gifs":["b.gif"],"duration":4}}}
        """
        let dir = try makePack("explicit", manifest: manifest, gifs: ["a/idle.gif", "b.gif"])
        let pack = try PackLoader().load(directory: dir)
        let idle = try XCTUnwrap(pack.states["idle"])
        XCTAssertEqual(idle.gifs.count, 2)
        XCTAssertEqual(idle.gifs[1].offsetY, -2)
        XCTAssertEqual(idle.gifs[1].scale, 0.8)
        XCTAssertEqual(idle.position, .center)
        XCTAssertEqual(pack.manifest.facing, .left)
        XCTAssertEqual(pack.durations, ["dance": 4])
    }

    func testRejectsPackWithoutIdle() throws {
        let dir = try makePack("noidle", manifest: basic, gifs: ["happy.gif"])
        XCTAssertThrowsError(try PackLoader().load(directory: dir)) { XCTAssertEqual($0 as? PackError, .noIdle) }
    }

    func testRejectsPathTraversal() throws {
        let outside = root.appendingPathComponent("secret.gif")
        try TestGIF.write(to: outside)
        for bad in ["../secret.gif", "/etc/passwd.gif", "~/x.gif", "a/../../secret.gif", "./idle.gif", "a//b.gif", "idle.png", ""] {
            let manifest = #"{"name":"T","author":"A","license":"MIT","states":{"idle":{"gifs":["\#(bad)"]}}}"#
            let dir = try makePack("trav", manifest: manifest, gifs: ["idle.gif"])
            XCTAssertThrowsError(try PackLoader().load(directory: dir), "accepted \(bad)")
            try FileManager.default.removeItem(at: dir)
        }
    }

    func testRejectsSymlinkEscapingThePack() throws {
        let outside = root.appendingPathComponent("outside.gif")
        try TestGIF.write(to: outside)
        let manifest = #"{"name":"T","author":"A","license":"MIT","states":{"idle":{"gifs":["link.gif"]}}}"#
        let dir = try makePack("sym", manifest: manifest, gifs: [])
        try FileManager.default.createSymbolicLink(at: dir.appendingPathComponent("link.gif"), withDestinationURL: outside)
        XCTAssertThrowsError(try PackLoader().load(directory: dir)) { XCTAssertEqual($0 as? PackError, .invalidPath("link.gif")) }
    }

    func testRejectsFakeGIFAndOversizedGIF() throws {
        let dir = try makePack("fake", manifest: basic, gifs: [])
        try Data("hello".utf8).write(to: dir.appendingPathComponent("idle.gif"))
        XCTAssertThrowsError(try PackLoader().load(directory: dir)) { XCTAssertEqual($0 as? PackError, .notGIF("idle.gif")) }

        try TestGIF.write(to: dir.appendingPathComponent("idle.gif"))
        var limits = PackLimits()
        limits.maxGIFBytes = 10
        XCTAssertThrowsError(try PackLoader(limits: limits).load(directory: dir)) { XCTAssertEqual($0 as? PackError, .fileTooLarge("idle.gif")) }
    }

    func testRejectsBadManifests() throws {
        let cases = [
            #"{"author":"A","license":"MIT"}"#,
            #"{"name":"","author":"A","license":"MIT"}"#,
            #"{"name":"N","author":"A","license":"MIT","schemaVersion":2}"#,
            #"{"name":"N","author":"A","license":"MIT","states":{"idle":{"gifs":[{"file":"idle.gif","scale":9}]}}}"#,
            #"{"name":"N","author":"A","license":"MIT","states":{"Bad State":{"gifs":["idle.gif"]}}}"#,
        ]
        for (i, manifest) in cases.enumerated() {
            let dir = try makePack("bad\(i)", manifest: manifest, gifs: ["idle.gif"])
            XCTAssertThrowsError(try PackLoader().load(directory: dir), "accepted case \(i)")
        }
    }

    func testRejectsInvalidFolderName() throws {
        let dir = try makePack("has space", manifest: basic, gifs: ["idle.gif"])
        XCTAssertThrowsError(try PackLoader().load(directory: dir))
    }

    func testDiscoveryUserPackOverridesBuiltIn() throws {
        let builtIn = root.appendingPathComponent("builtin")
        let user = root.appendingPathComponent("user")
        try makePack("shared", manifest: #"{"name":"Built","author":"A","license":"MIT"}"#, gifs: ["idle.gif"], in: builtIn)
        try makePack("shared", manifest: #"{"name":"Mine","author":"A","license":"MIT"}"#, gifs: ["idle.gif"], in: user)
        try makePack("_template", manifest: basic, gifs: ["idle.gif"], in: user)
        try makePack("broken", manifest: "{", gifs: [], in: user)
        let discovery = PackLoader().discover(builtIn: [builtIn], user: [user])
        XCTAssertEqual(discovery.packs.map(\.id), ["shared"])
        XCTAssertEqual(discovery.pack(id: "shared")?.manifest.name, "Mine")
        XCTAssertFalse(discovery.pack(id: "shared")!.isBuiltIn)
        XCTAssertEqual(discovery.failures.count, 1)
    }

    func testGIFDecoder() throws {
        let small = root.appendingPathComponent("small.gif")
        try TestGIF.write(to: small, frames: 3, width: 10, height: 6, delay: 0.25)
        let animation = try GIFDecoder.decode(url: small, smooth: false)
        XCTAssertEqual(animation.frames.count, 3)
        XCTAssertEqual(animation.pixelSize, CGSize(width: 10, height: 6))
        XCTAssertEqual(animation.duration, 0.75, accuracy: 0.01)

        let big = root.appendingPathComponent("big.gif")
        try TestGIF.write(to: big, frames: 2, width: 480, height: 270, delay: 0.01)
        let shrunk = try GIFDecoder.decode(url: big, smooth: true)
        XCTAssertEqual(shrunk.pixelSize.height, CGFloat(GIFDecoder.maxPixelHeight))
        XCTAssertEqual(shrunk.pixelSize.width, 213)
        XCTAssertEqual(shrunk.delays.first, 0.1)
    }
}
#endif
