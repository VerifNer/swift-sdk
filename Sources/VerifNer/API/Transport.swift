import Foundation

/// One HTTP exchange. `onSent` gets the number of body bytes handed over so
/// far, as they go. Cancelling the calling task cancels the request.
protocol Transport: Sendable {
    func send(
        _ request: URLRequest,
        body: Data?,
        onSent: (@Sendable (Int64) -> Void)?
    ) async throws -> (status: Int, body: Data)
}

/// The production transport: one ephemeral `URLSession` for the whole SDK,
/// so nothing is cached on disk (no answer, no cookie, no credential). The
/// client keeps its own timeouts (a stall, a cap per try), so the session's
/// are set out of their way.
struct URLSessionTransport: Transport {
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.timeoutIntervalForRequest = 600
        c.timeoutIntervalForResource = 600
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    func send(
        _ request: URLRequest,
        body: Data?,
        onSent: (@Sendable (Int64) -> Void)?
    ) async throws -> (status: Int, body: Data) {
        let data: Data
        let response: URLResponse
        if let body {
            (data, response) = try await Self.session.upload(
                for: request,
                from: body,
                delegate: onSent.map(ProgressDelegate.init)
            )
        } else {
            (data, response) = try await Self.session.data(for: request)
        }
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (http.statusCode, data)
    }
}

// `@unchecked`: its only state is a `let` closure that is itself `Sendable`;
// NSObject keeps the compiler from seeing that.
private final class ProgressDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let onSent: @Sendable (Int64) -> Void

    init(_ onSent: @escaping @Sendable (Int64) -> Void) {
        self.onSent = onSent
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        onSent(totalBytesSent)
    }
}

/// A multipart/form-data body.
struct Multipart {
    let boundary = "VerifNer-\(UUID().uuidString)"
    private(set) var data = Data()

    var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    mutating func field(_ name: String, _ value: String) {
        append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n")
        append(value)
        append("\r\n")
    }

    mutating func jpeg(_ name: String, filename: String, _ bytes: Data) {
        append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\n")
        append("Content-Type: image/jpeg\r\n\r\n")
        data.append(bytes)
        append("\r\n")
    }

    func finished() -> Data {
        var d = data
        d.append(Data("--\(boundary)--\r\n".utf8))
        return d
    }

    private mutating func append(_ s: String) {
        data.append(Data(s.utf8))
    }
}
