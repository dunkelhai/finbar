#if canImport(XCTest)
import Network
import XCTest
@testable import FinbarCore

final class HTTPParserTests: XCTestCase {
    let parser = HTTPRequestParser()

    func request(_ head: String, body: String = "") -> Data {
        Data((head + "\r\n\r\n" + body).utf8)
    }

    func testCompleteRequest() {
        let data = request("POST /event HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Type: application/json\r\nContent-Length: 2", body: "{}")
        guard case .complete(let req) = parser.parse(data) else { return XCTFail("not complete") }
        XCTAssertEqual(req.path, "/event")
        XCTAssertEqual(req.headers["content-type"], "application/json")
        XCTAssertEqual(req.body, Data("{}".utf8))
    }

    func testNeedsMoreUntilBodyArrives() {
        XCTAssertEqual(parser.parse(Data("POST /event HTTP/1.1\r\nContent-Le".utf8)), .needMore)
        XCTAssertEqual(parser.parse(request("POST /event HTTP/1.1\r\nContent-Length: 10", body: "{}")), .needMore)
    }

    func testRejections() {
        XCTAssertEqual(parser.parse(request("GET /event HTTP/1.1\r\nContent-Length: 0")), .failure(.methodNotAllowed))
        XCTAssertEqual(parser.parse(request("POST /other HTTP/1.1\r\nContent-Length: 0")), .failure(.notFound))
        XCTAssertEqual(parser.parse(request("POST /event HTTP/1.1")), .failure(.lengthRequired))
        XCTAssertEqual(parser.parse(request("POST /event HTTP/1.1\r\nContent-Length: 999999")), .failure(.payloadTooLarge))
        XCTAssertEqual(parser.parse(request("POST /event HTTP/1.1\r\nTransfer-Encoding: chunked\r\nContent-Length: 1")), .failure(.badRequest))
        XCTAssertEqual(parser.parse(request("POST /event HTTP/1.1\r\nContent-Length: 1\r\nContent-Length: 2")), .failure(.badRequest))
        XCTAssertEqual(parser.parse(request("POST /event SPDY/3")), .failure(.badRequest))
        XCTAssertEqual(parser.parse(Data(String(repeating: "a", count: 9000).utf8)), .failure(.headersTooLarge))
    }

    func testPolicy() {
        let policy = EventRequestPolicy(token: "secret-token-1234", sources: ["claude-code", "generic"])
        func req(_ headers: [String: String]) -> HTTPRequest {
            HTTPRequest(method: "POST", path: "/event", headers: headers, body: Data())
        }
        let ok = ["content-type": "application/json", "x-finbar-token": "secret-token-1234"]
        XCTAssertEqual(try policy.check(req(ok)).get(), "claude-code")
        XCTAssertEqual(try policy.check(req(ok.merging(["x-finbar-source": "generic"]) { $1 })).get(), "generic")
        XCTAssertEqual(policy.check(req(ok.merging(["x-finbar-source": "nope"]) { $1 })), .failure(HTTPError(.badRequest)))
        XCTAssertEqual(policy.check(req(ok.merging(["origin": "https://evil.example"]) { $1 })), .failure(HTTPError(.forbidden)))
        XCTAssertEqual(policy.check(req(["content-type": "text/plain", "x-finbar-token": "secret-token-1234"])), .failure(HTTPError(.unsupportedMediaType)))
        XCTAssertEqual(policy.check(req(["content-type": "application/json"])), .failure(HTTPError(.unauthorized)))
        XCTAssertEqual(policy.check(req(["content-type": "application/json", "x-finbar-token": "wrong"])), .failure(HTTPError(.unauthorized)))
        let open = EventRequestPolicy(token: nil, sources: ["claude-code"])
        XCTAssertEqual(try open.check(req(["content-type": "application/json"])).get(), "claude-code")
    }
}

final class HTTPServerTests: XCTestCase {
    func post(_ port: UInt16, body: String, headers: [String: String]) throws -> Int {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/event")!)
        request.httpMethod = "POST"
        request.httpBody = Data(body.utf8)
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        let done = expectation(description: "response")
        var status = -1
        URLSession.shared.dataTask(with: request) { _, response, _ in
            status = (response as? HTTPURLResponse)?.statusCode ?? -1
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 5)
        return status
    }

    func testServerAcceptsValidEventsOnLoopback() throws {
        let port = UInt16.random(in: 50000...60000)
        let server = HTTPEventServer(port: port, token: "tok-0123456789abcdef", decoders: [ClaudeCodeDecoder(), GenericDecoder()])
        let ready = expectation(description: "ready")
        server.onReady = { _ in ready.fulfill() }
        var events: [MascotEvent] = []
        let lock = NSLock()
        try server.start { event in lock.lock(); events.append(event); lock.unlock() }
        defer { server.stop() }
        wait(for: [ready], timeout: 5)

        let headers = ["Content-Type": "application/json", "X-Finbar-Token": "tok-0123456789abcdef"]
        XCTAssertEqual(try post(port, body: #"{"hook_event_name":"Stop","prompt":"x"}"#, headers: headers), 204)
        XCTAssertEqual(try post(port, body: #"{"state":"happy"}"#, headers: headers.merging(["X-Finbar-Source": "generic"]) { $1 }), 204)
        XCTAssertEqual(try post(port, body: "{}", headers: headers), 400)
        XCTAssertEqual(try post(port, body: "{}", headers: ["Content-Type": "application/json"]), 401)

        lock.lock()
        XCTAssertEqual(events.map(\.name), ["Stop", "state"])
        XCTAssertEqual(events.last?.explicitState, .happy)
        lock.unlock()
    }
}
#endif
