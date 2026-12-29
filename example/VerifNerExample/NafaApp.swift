// Nafa, a fictional fintech, verifies its users with VerifNer:
//   1. the server opens a session with the secret key (example/server);
//   2. the app shows VerifNerFlow with that session, in Nafa's colours;
//   3. VerifNer sends the verdict to the server's webhook, which updates the
//      account, and the app follows the account live.
// The developer panel shows each step as it happens. The app never holds a
// key: only the session id and its client token, from the server.
import SwiftUI
import VerifNer
#if VERIFNER_NFC
import VerifNerNFC
#endif

@main
struct NafaApp: App {
    var body: some Scene {
        WindowGroup {
            Nafa()
                .preferredColorScheme(.dark)
        }
    }
}

/// The chip reader, when this build has one (`VERIFNER_NFC = YES` in
/// Config/Example.xcconfig, and docs/nfc.md). Without it the flow counts the
/// phone as having no reader.
private func chipReader() -> (any ChipReading)? {
    #if VERIFNER_NFC
    NFCChipReader()
    #else
    nil
    #endif
}

struct Nafa: View {
    @StateObject private var server = ServerFollower()
    @AppStorage("serverUrl") private var serverUrl = defaultServerUrl
    @State private var session: Session?
    @State private var scenario: Scenario?
    // The chip is read when the phone can (built with the reader, docs/nfc.md).
    @State private var nfc: NfcPolicy = .optional
    // `-openDevPanel YES` in the scheme's arguments opens it at launch.
    @State private var devOpen = UserDefaults.standard.bool(forKey: "openDevPanel")
    @State private var starting = false
    @State private var error: String?

    private var api: Api { Api(base: serverUrl) }

    var body: some View {
        ZStack {
            C.bg.ignoresSafeArea()
            Home(
                status: server.account?.status,
                online: server.online,
                serverUrl: serverUrl,
                starting: starting,
                error: error,
                onVerify: { Task { await verify() } },
                onOpenDev: { withAnimation(.easeOut(duration: 0.2)) { devOpen = true } }
            )
            if devOpen {
                DevPanel(
                    onClose: { withAnimation(.easeOut(duration: 0.2)) { devOpen = false } },
                    online: server.online,
                    serverUrl: $serverUrl,
                    api: server.apiUrl,
                    webhook: server.webhook,
                    webhookUrl: server.webhookUrl,
                    log: server.log,
                    scenario: $scenario,
                    nfc: $nfc,
                    nfcBuilt: chipReader() != nil,
                    onReset: { [api] in Task { try? await api.resetAccount() } }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .fullScreenCover(item: $session) { s in
            VerifNerFlow(
                sessionId: s.sessionId,
                clientToken: s.clientToken,
                apiUrl: s.apiUrl,
                options: VerifNerFlowOptions(
                    lang: .fr,
                    theme: .dark,
                    // Nafa's colours (Theme.swift).
                    appearance: flowAppearance,
                    nfc: nfc,
                    chipReader: chipReader()
                ),
                // Only "the photos went through": the verdict reaches the
                // server by webhook, and the account follows it.
                onComplete: { [api] _ in Task { try? await api.submitted(s.sessionId) } },
                // A code for the timeline, never what the document says.
                onError: { e in server.addLocal("Erreur dans le parcours", e.code) },
                onExit: { session = nil }
            )
            .id(s.sessionId)
        }
        // Follows the server; again from the start when its address changes.
        .task(id: serverUrl) { await server.follow(api) }
    }

    private func verify() async {
        starting = true
        error = nil
        defer { starting = false }
        do {
            session = try await api.openSession(scenario)
        } catch {
            server.addLocal("Session refusée par le serveur", "\(error)")
            self.error = "Impossible d’ouvrir une session. Le serveur de démo a-t-il une clé de test ?"
        }
    }
}
