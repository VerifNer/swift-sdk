// VerifNer's API, called with the secret key. Only the server ever holds it.
import Foundation

/// One call to the VerifNer API. Tests pass a fake.
public protocol Upstream: Sendable {
    /// The answer's JSON; throws ``UpstreamError`` on a status outside 2xx.
    func call(_ method: String, _ path: String, _ body: JSON?) async throws -> JSON
}

/// VerifNer answered with an error (`status` 0: it could not be reached).
/// Says which call and the error code, never the key.
public struct UpstreamError: Error, Sendable, Equatable, CustomStringConvertible {
    public let method: String
    public let path: String
    public let status: Int
    public let code: String

    public init(method: String, path: String, status: Int, code: String) {
        self.method = method
        self.path = path
        self.status = status
        self.code = code
    }

    public var description: String {
        status == 0 ? "\(method) \(path): \(code)"
            : "\(method) \(path): \(status) \(code)".trimmingCharacters(in: .whitespaces)
    }
}

/// The real API, over URLSession.
public struct VerifNerAPI: Upstream {
    /// e.g. `https://api.verifner.com`, no trailing slash.
    public let api: String
    private let key: String
    private let session: URLSession

    public init(api: String, key: String, session: URLSession = .shared) {
        self.api = api
        self.key = key
        self.session = session
    }

    public func call(_ method: String, _ path: String, _ body: JSON?) async throws -> JSON {
        guard let url = URL(string: api + path) else { throw URLError(.badURL) }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.httpMethod = method
        req.setValue("Bearer \(key)", forHTTPHeaderField: "authorization")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "content-type")
            req.httpBody = body.data()
        }
        let data: Data, res: URLResponse
        do {
            (data, res) = try await session.data(for: req)
        } catch {
            // The API could not be reached: say so in one line.
            throw UpstreamError(method: method, path: path, status: 0, code: error.localizedDescription)
        }
        let status = (res as? HTTPURLResponse)?.statusCode ?? 0
        let json = JSON.parse(data)
        guard (200...299).contains(status) else {
            let code = json?["error"]?["code"]?.string ?? ""
            throw UpstreamError(method: method, path: path, status: status, code: code)
        }
        return json ?? [:]
    }
}

/// Why `key` cannot run the demo, or nil. The demo never uses a live key.
public func keyProblem(_ key: String?) -> String? {
    guard let key, key.hasPrefix("vn_test_") else {
        return "Set VERIFNER_API_KEY to a test key (vn_test_…, console → Clés API). The demo never uses a live key."
    }
    return nil
}
