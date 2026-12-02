import Foundation

public struct HTTPLimits: Equatable, Sendable {
    public var maxHeaderBytes = 8 * 1024
    public var maxBodyBytes = 64 * 1024
    /// The whole request must arrive within this time.
    public var readTimeout: TimeInterval = 2
    public var maxConnections = 16

    public init() {}
}

public struct HTTPStatus: Equatable, Sendable {
    public let code: Int
    public let reason: String

    public static let noContent = HTTPStatus(code: 204, reason: "No Content")
    public static let badRequest = HTTPStatus(code: 400, reason: "Bad Request")
    public static let unauthorized = HTTPStatus(code: 401, reason: "Unauthorized")
    public static let forbidden = HTTPStatus(code: 403, reason: "Forbidden")
    public static let notFound = HTTPStatus(code: 404, reason: "Not Found")
    public static let methodNotAllowed = HTTPStatus(code: 405, reason: "Method Not Allowed")
    public static let requestTimeout = HTTPStatus(code: 408, reason: "Request Timeout")
    public static let lengthRequired = HTTPStatus(code: 411, reason: "Length Required")
    public static let payloadTooLarge = HTTPStatus(code: 413, reason: "Payload Too Large")
    public static let unsupportedMediaType = HTTPStatus(code: 415, reason: "Unsupported Media Type")
    public static let headersTooLarge = HTTPStatus(code: 431, reason: "Request Header Fields Too Large")
    public static let serviceUnavailable = HTTPStatus(code: 503, reason: "Service Unavailable")

    public var responseData: Data {
        Data("HTTP/1.1 \(code) \(reason)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
    }
}

public struct HTTPRequest: Equatable, Sendable {
    public let method: String
    public let path: String
    /// Header names are lowercased.
    public let headers: [String: String]
    public let body: Data
}

public enum HTTPParseResult: Equatable {
    case needMore
    case complete(HTTPRequest)
    case failure(HTTPStatus)
}

/// A deliberately small HTTP/1.1 request parser: one `POST /event` with a
/// `Content-Length` body. Anything else is rejected early.
public struct HTTPRequestParser {
    public let limits: HTTPLimits
    public static let eventPath = "/event"

    public init(limits: HTTPLimits = HTTPLimits()) {
        self.limits = limits
    }

    public func parse(_ input: Data) -> HTTPParseResult {
        let buffer = Data(input)  // zero-based indices
        guard let end = buffer.range(of: Data("\r\n\r\n".utf8)) else {
            return buffer.count > limits.maxHeaderBytes ? .failure(.headersTooLarge) : .needMore
        }
        guard end.lowerBound <= limits.maxHeaderBytes else { return .failure(.headersTooLarge) }
        guard let head = String(data: buffer[..<end.lowerBound], encoding: .ascii) else { return .failure(.badRequest) }

        var lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: false)
        guard requestLine.count == 3, requestLine[2] == "HTTP/1.1" || requestLine[2] == "HTTP/1.0" else {
            return .failure(.badRequest)
        }
        let method = String(requestLine[0])
        let path = String(requestLine[1])
        guard method == "POST" else { return .failure(.methodNotAllowed) }
        guard path == Self.eventPath else { return .failure(.notFound) }

        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":"), !line.hasPrefix(" "), !line.hasPrefix("\t") else {
                return .failure(.badRequest)
            }
            let name = line[..<colon].lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !name.contains(" ") else { return .failure(.badRequest) }
            if let existing = headers[name], name == "content-length", existing != value { return .failure(.badRequest) }
            headers[name] = value
        }
        if headers["transfer-encoding"] != nil { return .failure(.badRequest) }
        guard let lengthText = headers["content-length"] else { return .failure(.lengthRequired) }
        guard let length = Int(lengthText), length >= 0 else { return .failure(.badRequest) }
        guard length <= limits.maxBodyBytes else { return .failure(.payloadTooLarge) }

        let bodyStart = end.upperBound
        guard buffer.count - bodyStart >= length else { return .needMore }
        let body = buffer[bodyStart..<(bodyStart + length)]
        return .complete(HTTPRequest(method: method, path: path, headers: headers, body: Data(body)))
    }
}

/// Security checks for `POST /event`, separate from parsing so they are easy to test.
public struct EventRequestPolicy {
    public static let tokenHeader = "x-finbar-token"
    public static let sourceHeader = "x-finbar-source"
    public static let defaultSource = "claude-code"

    public var token: String?
    public var sources: Set<String>

    public init(token: String?, sources: Set<String>) {
        self.token = token
        self.sources = sources
    }

    /// Returns the source id to decode with, or the status to reject with.
    public func check(_ request: HTTPRequest) -> Result<String, HTTPError> {
        // Browsers always send Origin on cross-site POSTs; tools like curl do not.
        // Rejecting it stops web pages from poking the local server.
        if request.headers["origin"] != nil { return .failure(HTTPError(.forbidden)) }
        let contentType = request.headers["content-type"]?.lowercased() ?? ""
        guard contentType.hasPrefix("application/json") else { return .failure(HTTPError(.unsupportedMediaType)) }
        if let token, !token.isEmpty {
            guard let sent = request.headers[Self.tokenHeader], Self.constantTimeEqual(sent, token) else {
                return .failure(HTTPError(.unauthorized))
            }
        }
        let source = request.headers[Self.sourceHeader] ?? Self.defaultSource
        guard sources.contains(source) else { return .failure(HTTPError(.badRequest)) }
        return .success(source)
    }

    static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        var difference: UInt8 = 0
        for i in 0..<x.count { difference |= x[i] ^ y[i] }
        return difference == 0
    }
}

public struct HTTPError: Error, Equatable {
    public let status: HTTPStatus
    public init(_ status: HTTPStatus) { self.status = status }
}
