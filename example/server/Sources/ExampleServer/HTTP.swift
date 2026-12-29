// Just enough HTTP/1.1 for a demo: one request per connection, a body only
// with Content-Length, and limits on everything a client sends.
import Foundation

public struct HTTPRequest: Sendable {
    public var method: String
    /// The path without the query.
    public var path: String
    public var query: [String: String]
    /// Header names in lower case.
    public var headers: [String: String]
    public var body: Data

    public init(method: String, path: String, query: [String: String] = [:], headers: [String: String] = [:], body: Data = Data()) {
        self.method = method
        self.path = path
        self.query = query
        self.headers = headers
        self.body = body
    }

    /// `target` as on the request line, e.g. `/api/state?after=3`.
    public init(_ method: String, _ target: String, headers: [String: String] = [:], body: Data = Data()) {
        let (path, query) = splitTarget(target)
        self.init(method: method, path: path, query: query, headers: headers, body: body)
    }
}

public struct HTTPResponse: Sendable {
    public var status: Int
    public var body: Data

    public init(status: Int, body: Data) {
        self.status = status
        self.body = body
    }

    /// A JSON answer.
    public static func json(_ status: Int, _ value: JSON) -> HTTPResponse {
        HTTPResponse(status: status, body: value.data())
    }

    /// The bytes on the wire. Nothing is cached: every answer is the state
    /// of the moment.
    public func serialized() -> Data {
        var head = "HTTP/1.1 \(status) \(reason(status))\r\n"
        head += "Content-Type: application/json; charset=utf-8\r\n"
        head += "Content-Length: \(body.count)\r\n"
        head += "Cache-Control: no-store\r\n"
        head += "Connection: close\r\n\r\n"
        var out = Data(head.utf8)
        out.append(body)
        return out
    }
}

/// The most a request line and its headers may take.
public let maxHeaderBytes = 16 * 1024
/// The most a body may take: the app's calls and a webhook event are a few
/// kilobytes.
public let maxBodyBytes = 1024 * 1024

/// Reads one request from bytes as they arrive.
public struct RequestParser: Sendable {
    public enum Outcome: Sendable {
        /// Not complete yet.
        case more
        case request(HTTPRequest)
        /// The client sent something this server will not read; answer with
        /// this status and close.
        case refuse(Int)
    }

    private var buffer = Data()
    private var head: (HTTPRequest, Int)?

    public init() {}

    public mutating func feed(_ bytes: Data) -> Outcome {
        buffer.append(bytes)
        if head == nil {
            guard let end = buffer.firstRange(of: Data("\r\n\r\n".utf8)) else {
                return buffer.count > maxHeaderBytes ? .refuse(431) : .more
            }
            guard end.lowerBound <= maxHeaderBytes else { return .refuse(431) }
            guard let text = String(data: buffer[buffer.startIndex..<end.lowerBound], encoding: .utf8) else { return .refuse(400) }
            var lines = text.components(separatedBy: "\r\n")
            let first = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: true)
            guard first.count == 3, first[2].hasPrefix("HTTP/1."), first[1].hasPrefix("/") else { return .refuse(400) }
            var headers: [String: String] = [:]
            for line in lines {
                guard let colon = line.firstIndex(of: ":") else { return .refuse(400) }
                let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                guard !name.isEmpty else { return .refuse(400) }
                headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
            if headers["transfer-encoding"] != nil { return .refuse(411) }
            var length = 0
            if let l = headers["content-length"] {
                guard let n = Int(l), n >= 0 else { return .refuse(400) }
                guard n <= maxBodyBytes else { return .refuse(413) }
                length = n
            }
            buffer.removeSubrange(buffer.startIndex..<end.upperBound)
            head = (HTTPRequest(String(first[0]), String(first[1]), headers: headers), length)
        }
        guard let h = head else { return .more }
        let (request, length) = h
        if buffer.count < length { return .more }
        var complete = request
        complete.body = Data(buffer.prefix(length))
        return .request(complete)
    }
}

func splitTarget(_ target: String) -> (String, [String: String]) {
    guard let q = target.firstIndex(of: "?") else { return (target, [:]) }
    var query: [String: String] = [:]
    for pair in target[target.index(after: q)...].split(separator: "&") {
        let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        let k = String(kv[0]).removingPercentEncoding ?? String(kv[0])
        let v = kv.count > 1 ? (String(kv[1]).removingPercentEncoding ?? String(kv[1])) : ""
        query[k] = v
    }
    return (String(target[..<q]), query)
}

private func reason(_ status: Int) -> String {
    switch status {
    case 200: "OK"
    case 400: "Bad Request"
    case 404: "Not Found"
    case 409: "Conflict"
    case 411: "Length Required"
    case 413: "Content Too Large"
    case 431: "Request Header Fields Too Large"
    case 502: "Bad Gateway"
    default: "Status"
    }
}
