// The check every webhook receiver runs before trusting a VerifNer event.
//
// The `VerifNer-Signature` header is `t=<unix seconds>,v1=<hex>`, where v1 is
// the HMAC-SHA256, keyed with the endpoint's secret, of "<t>.<raw body>".
import CryptoKit
import Foundation

/// Signatures older (or newer) than this many seconds are refused, as
/// VerifNer's own receivers do: a captured request cannot be replayed later.
public let signatureTolerance: Int = 300

/// Whether `header` signs `body` with `secret`, within ``signatureTolerance``
/// of `now`. Compares in constant time.
public func signatureOk(_ header: String?, _ body: Data, _ secret: String?, now: Date = Date()) -> Bool {
    guard let secret, !secret.isEmpty, let header else { return false }
    var parts: [String: String] = [:]
    for kv in header.split(separator: ",", omittingEmptySubsequences: false) {
        guard let i = kv.firstIndex(of: "="), i > kv.startIndex else { continue }
        let k = kv[..<i].trimmingCharacters(in: .whitespaces)
        parts[k] = kv[kv.index(after: i)...].trimmingCharacters(in: .whitespaces)
    }
    guard let tText = parts["t"], let t = Int(tText), let v1 = parts["v1"], !v1.isEmpty else { return false }
    let at = Int(now.timeIntervalSince1970.rounded(.down))
    guard abs(at - t) <= signatureTolerance else { return false }
    return same(sign(secret, t, body), v1)
}

/// The v1 value for `body` sent at `t` (seconds).
public func sign(_ secret: String, _ t: Int, _ body: Data) -> String {
    var message = Data("\(t).".utf8)
    message.append(body)
    let mac = HMAC<SHA256>.authenticationCode(for: message, using: SymmetricKey(data: Data(secret.utf8)))
    return mac.map { String(format: "%02x", $0) }.joined()
}

private func same(_ a: String, _ b: String) -> Bool {
    let x = Array(a.utf8), y = Array(b.utf8)
    guard x.count == y.count else { return false }
    var diff: UInt8 = 0
    for i in x.indices { diff |= x[i] ^ y[i] }
    return diff == 0
}
