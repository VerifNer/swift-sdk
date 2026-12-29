// The example app's server.
//
//   VERIFNER_API_KEY=vn_test_… VERIFNER_WEBHOOK_SECRET=… swift run
//
// VERIFNER_API_URL points it at another API (default
// https://api.verifner.com), PORT at another port (default 3000), HOST at
// one interface (default every one, so a phone on the same network reaches
// it; HOST=127.0.0.1 for this Mac and its simulators only).
//
// Webhooks reach it one of two ways:
//   - on your machine: `npx @verifner/cli listen --forward localhost:3000/webhooks/verifner`
//     prints a secret: pass it as VERIFNER_WEBHOOK_SECRET;
//   - at a public https address (a tunnel, a deployed copy): set PUBLIC_URL and
//     the server registers its own endpoint with POST /v1/webhooks once, and
//     keeps the secret it gets back in example/server/.webhook.json.
import ExampleServer
import Foundation

// Each line as it is printed, also into a pipe or a file.
setvbuf(stdout, nil, _IOLBF, 0)

let env = ProcessInfo.processInfo.environment
func trimmed(_ url: String?) -> String? {
    guard var u = url, !u.isEmpty else { return nil }
    while u.hasSuffix("/") { u.removeLast() }
    return u
}

let api = trimmed(env["VERIFNER_API_URL"]) ?? "https://api.verifner.com"
let port = UInt16(env["PORT"] ?? "") ?? 3000
let host = env["HOST"].flatMap { $0.isEmpty ? nil : $0 }
let publicUrl = trimmed(env["PUBLIC_URL"])
let secret = env["VERIFNER_WEBHOOK_SECRET"].flatMap { $0.isEmpty ? nil : $0 }
// Next to Package.swift, ignored by git.
let hookFile = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent(".webhook.json")

if let problem = keyProblem(env["VERIFNER_API_KEY"]) {
    FileHandle.standardError.write(Data((problem + "\n").utf8))
    exit(1)
}
let key = env["VERIFNER_API_KEY"] ?? ""

let server = DemoServer(
    config: .init(api: api, webhookSecret: secret),
    upstream: VerifNerAPI(api: api, key: key)
)
let listener: Listener
do {
    listener = try Listener(server: server, port: port, host: host)
    _ = try await listener.start()
} catch {
    FileHandle.standardError.write(Data("cannot listen on port \(port): \(error)\n".utf8))
    exit(1)
}

if let publicUrl {
    do {
        try await server.registerWebhook(publicUrl: publicUrl, file: hookFile)
    } catch {
        FileHandle.standardError.write(Data("webhook registration failed: \(error)\n".utf8))
    }
}

print("demo server on http://localhost:\(port)  (API \(api))")
if host == nil {
    for address in lanAddresses() {
        print("  from a phone on this network: http://\(address):\(port)")
    }
}
let hook = await server.webhook
switch hook.mode {
case "registered":
    print("webhooks: \(hook.url ?? "")")
case "forward":
    print("webhooks: forwarded to http://localhost:\(port)\(hookPath)")
default:
    print("webhooks: none yet. Run `npx @verifner/cli listen --forward localhost:\(port)\(hookPath)` "
        + "and restart with VERIFNER_WEBHOOK_SECRET, or set PUBLIC_URL.")
}
await server.note("server", "Serveur démarré", detail: hook.mode == "none"
    ? "pas de webhook configuré"
    : hook.mode == "forward" ? "webhooks renvoyés par la CLI" : "endpoint de webhook enregistré")

// Serve until stopped (Ctrl-C).
while true {
    try? await Task.sleep(for: .seconds(3600))
}

/// This Mac's IPv4 addresses on its network interfaces, for the dev panel.
func lanAddresses() -> [String] {
    var list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0, let first = list else { return [] }
    defer { freeifaddrs(list) }
    var out: [String] = []
    for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
        let i = p.pointee
        guard let sa = i.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET),
              i.ifa_flags & UInt32(IFF_UP) != 0, i.ifa_flags & UInt32(IFF_LOOPBACK) == 0,
              String(cString: i.ifa_name).hasPrefix("en") else { continue }
        var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &name, socklen_t(name.count), nil, 0, NI_NUMERICHOST) == 0 {
            out.append(String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
        }
    }
    return out
}
