// The socket side: accepts connections with Network.framework, reads one
// request from each, answers and closes.
import Foundation
import Network
import os

public final class Listener: Sendable {
    private let listener: NWListener
    private let server: DemoServer
    private let queue = DispatchQueue(label: "verifner.example.listener")

    /// Listens on `port` (0: any free port) of every interface, or of `host`
    /// only (`127.0.0.1`: this machine only).
    public init(server: DemoServer, port: UInt16, host: String? = nil) throws {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { throw NWError.posix(.EINVAL) }
        if let host {
            params.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(host), port: nwPort)
            listener = try NWListener(using: params)
        } else {
            listener = try NWListener(using: params, on: nwPort)
        }
        self.server = server
    }

    /// Starts listening; returns the port once it is open.
    public func start() async throws -> UInt16 {
        let once = OSAllocatedUnfairLock(initialState: false)
        let listener = listener
        return try await withCheckedThrowingContinuation { (c: CheckedContinuation<UInt16, Error>) in
            listener.stateUpdateHandler = { state in
                let result: Result<UInt16, Error>?
                switch state {
                case .ready: result = .success(listener.port?.rawValue ?? 0)
                case let .failed(e), let .waiting(e): result = .failure(e)
                case .cancelled: result = .failure(CancellationError())
                default: result = nil
                }
                guard let result, once.withLock({ done in
                    defer { done = true }
                    return !done
                }) else { return }
                c.resume(with: result)
            }
            listener.newConnectionHandler = { [server, queue] connection in
                connection.start(queue: queue)
                Task { await serve(connection, server) }
            }
            listener.start(queue: queue)
        }
    }

    public func stop() {
        listener.cancel()
    }
}

/// How long a client may take to send its request.
let requestDeadline: Duration = .seconds(30)

private func serve(_ connection: NWConnection, _ server: DemoServer) async {
    // A client that never finishes its request is dropped.
    let deadline = Task {
        try? await Task.sleep(for: requestDeadline)
        if !Task.isCancelled { connection.cancel() }
    }
    var parser = RequestParser()
    var response: HTTPResponse?
    while response == nil {
        guard let bytes = await receive(connection) else {
            deadline.cancel()
            connection.cancel()
            return
        }
        switch parser.feed(bytes) {
        case .more: continue
        case let .refuse(status):
            response = .json(status, ["error": "bad request"])
        case let .request(req):
            deadline.cancel()
            response = await server.handle(req)
        }
    }
    deadline.cancel()
    let data = response?.serialized() ?? Data()
    connection.send(content: data, isComplete: true, completion: .contentProcessed { _ in
        connection.cancel()
    })
}

/// The next bytes, or nil once the client closed or the connection failed.
private func receive(_ connection: NWConnection) async -> Data? {
    await withCheckedContinuation { (c: CheckedContinuation<Data?, Never>) in
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, isComplete, error in
            if let data, !data.isEmpty {
                c.resume(returning: data)
            } else if isComplete || error != nil {
                c.resume(returning: nil)
            } else {
                c.resume(returning: Data())
            }
        }
    }
}
