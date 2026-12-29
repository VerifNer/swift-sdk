// The app talks to its own server only (example/server). The server holds
// the secret key and decides; the app shows what it is told.
import Foundation

/// Where the demo server is, as the phone sees it, until the developer
/// panel sets another: `VERIFNER_SERVER_URL` in Config/Example.xcconfig.
let defaultServerUrl: String = {
    let url = Bundle.main.object(forInfoDictionaryKey: "VNServerURL") as? String
    return url.flatMap { $0.isEmpty ? nil : $0 } ?? "http://localhost:3000"
}()

/// The account's state, as the server holds it.
enum AccountStatus: String, Sendable {
    case unverified, pending, verified, review, rejected
}

/// Who did something on the timeline.
enum Who: String, Sendable {
    case server, app, verifner
}

/// The fictional user's account.
struct Account: Sendable, Equatable {
    var status: AccountStatus
    var sessionId: String?
}

/// One thing that happened.
struct LogEntry: Sendable, Identifiable {
    var seq: Int
    var at: Date
    var actor: Who
    var title: String
    var detail: String?
    /// The event as the server shows it, indented: the decision, never the
    /// document.
    var json: String?

    var id: Int { seq }
}

/// How webhooks reach the server.
enum WebhookMode: String, Sendable {
    case forward, registered, none
}

/// What the server answered to a long poll.
struct ServerState: Sendable {
    var seq: Int
    var account: Account
    var webhook: WebhookMode
    var webhookUrl: String?
    var api: String
    var log: [LogEntry]
}

/// What the app needs to show the flow.
struct Session: Sendable, Identifiable {
    var sessionId: String
    var clientToken: String
    var apiUrl: URL

    var id: String { sessionId }
}

/// Test scenarios: any photo, a set outcome (test keys only).
enum Scenario: String, Sendable, CaseIterable {
    case verified, review, rejected, expired
    case faceMismatch = "face_mismatch"
}

struct ServerError: Error, CustomStringConvertible {
    var description: String
}

/// The server's calls.
struct Api: Sendable {
    var base: String

    private func call(_ path: String, body: [String: String]? = nil, timeout: TimeInterval = 30) async throws -> [String: Any] {
        guard let url = URL(string: base.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")) + path),
              url.scheme == "http" || url.scheme == "https" else {
            throw ServerError(description: "adresse invalide : \(base)")
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        if let body {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "content-type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, res) = try await URLSession.shared.data(for: req)
        let status = (res as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            throw ServerError(description: "\(path) : \(status)")
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    /// A session for the signed-in user, from the server.
    func openSession(_ scenario: Scenario?) async throws -> Session {
        let j = try await call("/api/session", body: scenario.map { ["scenario": $0.rawValue] } ?? [:])
        guard let id = j["sessionId"] as? String, let token = j["clientToken"] as? String,
              let api = (j["apiUrl"] as? String).flatMap(URL.init(string:)) else {
            throw ServerError(description: "réponse sans session")
        }
        return Session(sessionId: id, clientToken: token, apiUrl: api)
    }

    /// The photos went through (the verdict comes by webhook).
    func submitted(_ sessionId: String) async throws {
        _ = try await call("/api/submitted", body: ["sessionId": sessionId])
    }

    /// Back to an unverified account.
    func resetAccount() async throws {
        _ = try await call("/api/reset", body: [:])
    }

    /// Answers at once if anything happened after `after`, else within 25 s.
    func nextState(after: Int) async throws -> ServerState {
        let j = try await call("/api/state?after=\(after)&wait=1", timeout: 30)
        let account = j["account"] as? [String: Any] ?? [:]
        let hook = j["webhook"] as? [String: Any] ?? [:]
        let log = j["log"] as? [[String: Any]] ?? []
        return ServerState(
            seq: (j["seq"] as? NSNumber)?.intValue ?? 0,
            account: Account(
                status: (account["status"] as? String).flatMap(AccountStatus.init(rawValue:)) ?? .unverified,
                sessionId: account["session_id"] as? String
            ),
            webhook: (hook["mode"] as? String).flatMap(WebhookMode.init(rawValue:)) ?? .none,
            webhookUrl: hook["url"] as? String,
            api: j["api"] as? String ?? "",
            log: log.map(entry)
        )
    }
}

private func entry(_ j: [String: Any]) -> LogEntry {
    LogEntry(
        seq: (j["seq"] as? NSNumber)?.intValue ?? 0,
        at: (j["at"] as? String).flatMap(parseDate) ?? Date(),
        actor: (j["actor"] as? String).flatMap(Who.init(rawValue:)) ?? .server,
        title: j["title"] as? String ?? "",
        detail: j["detail"] as? String,
        json: j["json"].flatMap { value in
            guard JSONSerialization.isValidJSONObject(value),
                  let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            else { return nil }
            return String(decoding: data, as: UTF8.self)
        }
    )
}

/// An ISO 8601 time, with up to six decimals (the Dart server's) or none.
private func parseDate(_ text: String) -> Date? {
    var t = text
    if let dot = t.firstIndex(of: "."), let end = t[dot...].firstIndex(where: { !$0.isNumber && $0 != "." }) {
        let digits = t[t.index(after: dot)..<end]
        t.replaceSubrange(dot..<end, with: "." + digits.prefix(3).padding(toLength: 3, withPad: "0", startingAt: 0))
    }
    return (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(t))
        ?? (try? Date.ISO8601FormatStyle().parse(text))
}
