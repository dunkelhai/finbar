import Foundation
import Network

public enum HTTPServerError: Error, CustomStringConvertible {
    case invalidPort(UInt16)
    case failed(String)

    public var description: String {
        switch self {
        case .invalidPort(let port): return "invalid port \(port)"
        case .failed(let reason): return reason
        }
    }
}

/// The local event endpoint: `POST http://127.0.0.1:<port>/event`.
///
/// - Binds to the loopback interface only; nothing outside this Mac can connect.
/// - Accepts only `POST /event` with a JSON body up to 64 KB, read within 2 s.
/// - Requires the token from the config (unless `requireToken` is false).
/// - Never logs or stores the request body.
public final class HTTPEventServer: EventSource {
    public let id = "http"
    public let port: UInt16

    private let limits: HTTPLimits
    private let parser: HTTPRequestParser
    private let policy: EventRequestPolicy
    private let decoders: [String: PayloadDecoder]
    private let queue = DispatchQueue(label: "io.github.dunkelhai.finbar.http")
    private var listener: NWListener?
    private var active = 0
    private var emit: ((MascotEvent) -> Void)?

    /// Called once the listener is ready or has failed (on the server's queue).
    public var onReady: ((Result<Void, HTTPServerError>) -> Void)?

    public init(port: UInt16, token: String?, decoders: [PayloadDecoder], limits: HTTPLimits = HTTPLimits()) {
        self.port = port
        self.limits = limits
        self.parser = HTTPRequestParser(limits: limits)
        self.decoders = Dictionary(decoders.map { ($0.sourceID, $0) }, uniquingKeysWith: { first, _ in first })
        self.policy = EventRequestPolicy(token: token, sources: Set(self.decoders.keys))
    }

    public func start(emit: @escaping (MascotEvent) -> Void) throws {
        guard let nwPort = NWEndpoint.Port(rawValue: port), port != 0 else { throw HTTPServerError.invalidPort(port) }
        let parameters = NWParameters.tcp
        parameters.acceptLocalOnly = true
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: nwPort)
        let listener = try NWListener(using: parameters)
        self.emit = emit
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.onReady?(.success(()))
            case .failed(let error):
                self?.onReady?(.failure(.failed("cannot listen on 127.0.0.1:\(nwPort): \(error)")))
                listener.cancel()
            default:
                break
            }
        }
        self.listener = listener
        listener.start(queue: queue)
    }

    public func stop() {
        listener?.cancel()
        listener = nil
    }

    // MARK: Connections (all on `queue`)

    private final class Client {
        let connection: NWConnection
        var buffer = Data()
        var finished = false
        var released = false
        init(_ connection: NWConnection) { self.connection = connection }
    }

    private func accept(_ connection: NWConnection) {
        guard active < limits.maxConnections else {
            connection.cancel()
            return
        }
        active += 1
        let client = Client(connection)
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready: self?.receive(client)
            case .failed, .cancelled: self?.release(client)
            default: break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + limits.readTimeout) { [weak self] in
            guard let self, !client.finished else { return }
            self.finish(client, .requestTimeout)
        }
    }

    private func receive(_ client: Client) {
        client.connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, isComplete, error in
            guard let self, !client.finished else { return }
            if let data { client.buffer.append(data) }
            if client.buffer.count > self.limits.maxHeaderBytes + self.limits.maxBodyBytes {
                self.finish(client, .payloadTooLarge)
                return
            }
            switch self.parser.parse(client.buffer) {
            case .needMore:
                if isComplete || error != nil { self.finish(client, .badRequest) } else { self.receive(client) }
            case .failure(let status):
                self.finish(client, status)
            case .complete(let request):
                self.finish(client, self.handle(request))
            }
        }
    }

    private func handle(_ request: HTTPRequest) -> HTTPStatus {
        switch policy.check(request) {
        case .failure(let error):
            return error.status
        case .success(let source):
            guard let event = decoders[source]?.decode(request.body) else { return .badRequest }
            emit?(event)
            return .noContent
        }
    }

    private func finish(_ client: Client, _ status: HTTPStatus) {
        client.finished = true
        client.buffer = Data()
        client.connection.send(content: status.responseData, completion: .contentProcessed { _ in
            client.connection.cancel()
        })
    }

    private func release(_ client: Client) {
        guard !client.released else { return }
        client.released = true
        active -= 1
    }
}
