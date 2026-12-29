// Follows the server: the account and everything that happened, live. Long
// polling, so it works the same on every phone and network, with no socket.
import Foundation

/// The server as the app sees it.
@MainActor
final class ServerFollower: ObservableObject {
    @Published private(set) var online = false
    @Published private(set) var account: Account?
    @Published private(set) var webhook: WebhookMode?
    @Published private(set) var webhookUrl: String?
    @Published private(set) var apiUrl: String?
    @Published private(set) var log: [LogEntry] = []
    private var local = -1

    /// Follows the server at `api` until the task is cancelled (another
    /// address, the app closing).
    func follow(_ api: Api) async {
        online = false
        account = nil
        webhook = nil
        webhookUrl = nil
        apiUrl = nil
        log = []
        var seq = 0
        while !Task.isCancelled {
            do {
                let s = try await api.nextState(after: seq)
                if Task.isCancelled { return }
                // A restarted server counts from zero again: start over.
                if s.seq < seq { log = [] }
                seq = s.seq
                online = true
                account = s.account
                webhook = s.webhook
                webhookUrl = s.webhookUrl
                apiUrl = s.api
                if !s.log.isEmpty {
                    log = Array((log + s.log).suffix(200))
                }
            } catch {
                if Task.isCancelled { return }
                online = false
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    /// Something the app did, for the same timeline (never sent anywhere).
    func addLocal(_ title: String, _ detail: String? = nil) {
        log.append(LogEntry(seq: local, at: Date(), actor: .app, title: title, detail: detail))
        local -= 1
    }
}
