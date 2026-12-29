// What a developer wants to see during a demo: where the verification is,
// what the server received, and a way to try each outcome.
import SwiftUI
import VerifNer

private let scenarios: [(Scenario?, String)] = [
    (nil, "Photos réelles"),
    (.verified, "Vérifiée"),
    (.review, "En revue"),
    (.rejected, "Refusée"),
    (.expired, "Pièce expirée"),
    (.faceMismatch, "Autre visage"),
]

private let nfcPolicies: [(NfcPolicy, String)] = [
    (.off, "Désactivée"),
    (.optional, "Optionnelle"),
    (.required, "Obligatoire"),
]

private func actor(_ a: Who) -> (String, Color) {
    switch a {
    case .server: ("Serveur", C.accent)
    case .app: ("App", C.info)
    case .verifner: ("VerifNer", C.ok)
    }
}

private func time(_ t: Date) -> String {
    let c = Calendar.current.dateComponents([.hour, .minute, .second], from: t)
    return [c.hour, c.minute, c.second].map { String(format: "%02d", $0 ?? 0) }.joined(separator: ":")
}

/// Where the latest attempt is, read from the timeline since its session
/// opened.
func progress(_ log: [LogEntry]) -> (app: Bool, verifner: Bool, webhook: Bool, account: Bool) {
    let sorted = log.sorted { $0.at < $1.at }
    let since = sorted.lastIndex { $0.title == "Session ouverte" }.map { Array(sorted[$0...]) } ?? []
    func has(_ test: (LogEntry) -> Bool) -> Bool { since.contains(where: test) }
    let hook = has { $0.actor == .verifner && $0.title.hasSuffix("reçu") }
    let updated = has { $0.title.hasPrefix("Compte mis à jour") }
    return (
        app: has { $0.title == "Photos envoyées" || $0.title == "Parcours terminé" },
        verifner: hook || updated,
        webhook: hook,
        account: updated
    )
}

struct DevPanel: View {
    var onClose: () -> Void
    var online: Bool
    @Binding var serverUrl: String
    var api: String?
    var webhook: WebhookMode?
    var webhookUrl: String?
    var log: [LogEntry]
    @Binding var scenario: Scenario?
    @Binding var nfc: NfcPolicy
    /// Whether this build passes the flow a chip reader.
    var nfcBuilt: Bool
    var onReset: () -> Void

    @State private var draft = ""
    @FocusState private var editing: Bool

    var body: some View {
        let done = progress(log)
        let newest = log.sorted { $0.at > $1.at }
        let lastEvent = newest.first { $0.json != nil }
        GeometryReader { g in
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.5)
                    .ignoresSafeArea()
                    .onTapGesture(perform: onClose)
                    .accessibilityLabel("Fermer le panneau")
                    .accessibilityAddTraits(.isButton)

                VStack(spacing: 0) {
                    Capsule().fill(C.handle).frame(width: 40, height: 4).padding(.top, 10)
                    HStack {
                        T("Panneau développeur", size: 18, weight: .bold)
                        Spacer()
                        Button(action: onClose) {
                            Glyph(.close, color: C.mid, size: 20).frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Fermer")
                    }
                    .padding(EdgeInsets(top: 6, leading: 18, bottom: 0, trailing: 8))

                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Node(icon: .phone, label: "App", on: done.app)
                                Node(icon: .shield, label: "VerifNer", on: done.verifner)
                                Node(icon: .arrow, label: "Webhook", on: done.webhook)
                                Node(icon: .user, label: "Compte", on: done.account)
                            }
                            .padding(.vertical, 6)

                            VStack(alignment: .leading, spacing: 8) {
                                Line(k: "Serveur", v: "\(serverUrl) · \(online ? "connecté" : "injoignable")", ok: online)
                                Line(k: "API", v: api ?? "…")
                                Line(k: "Webhooks", v: webhookText, ok: webhook.map { $0 != WebhookMode.none })
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 12).fill(C.bg))

                            label("Adresse du serveur de démo")
                            HStack(spacing: 8) {
                                TextField("http://192.168.1.10:3000", text: $draft)
                                    .keyboardType(.URL)
                                    .textContentType(.URL)
                                    .autocapitalization(.none)
                                    .disableAutocorrection(true)
                                    .submitLabel(.done)
                                    .focused($editing)
                                    .onSubmit(apply)
                                    .font(.system(size: 14, design: .monospaced))
                                    .foregroundColor(C.text)
                                    .padding(.horizontal, 12)
                                    .frame(height: 40)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(C.bg))
                                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(C.line))
                                    .accessibilityLabel("Adresse du serveur de démo")
                                if draft != serverUrl {
                                    Button(action: apply) {
                                        T("Utiliser", size: 13, weight: .semibold, color: C.onAccent)
                                            .padding(.horizontal, 12)
                                            .frame(height: 40)
                                            .background(Capsule().fill(C.accent))
                                    }
                                    .buttonStyle(Pressed())
                                }
                            }
                            hint("Le serveur tel que le téléphone le voit : l’adresse de votre Mac sur le réseau local (le serveur l’affiche au démarrage), ou localhost dans le simulateur.")

                            label("Scénario de la prochaine vérification")
                            Chips(options: scenarios, value: scenario) { scenario = $0 }
                            hint(scenario != nil
                                ? "Clé de test : n’importe quelle photo suffit, le verdict est fixé par le scénario."
                                : "Les photos sont vraiment analysées. Utilisez un spécimen, jamais la pièce d’une vraie personne.")

                            label("Lecture de la puce (NFC)")
                            Chips(options: nfcPolicies, value: nfc) { nfc = $0 }
                            hint(nfcHint)

                            label("Ce qui s’est passé")
                            if newest.isEmpty { hint("Rien pour l’instant.") }
                            ForEach(newest.prefix(30)) { Entry(e: $0) }

                            if let json = lastEvent?.json {
                                label("Dernier événement reçu")
                                ScrollView([.vertical, .horizontal]) {
                                    T(json, size: 11.5, color: C.mid, height: 17, mono: true)
                                        .fixedSize()
                                        .padding(12)
                                }
                                .frame(maxWidth: .infinity, maxHeight: 260, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 12).fill(C.code))
                            }

                            NafaButton("Remettre le compte à zéro", kind: .outline, action: onReset)
                                .padding(.top, 8)
                        }
                        .padding(EdgeInsets(top: 0, leading: 18, bottom: 12, trailing: 18))
                    }
                }
                .padding(.bottom, g.safeAreaInsets.bottom + 12)
                .frame(maxHeight: (g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom) * 0.88)
                .fixedSize(horizontal: false, vertical: true)
                .background(TopRounded(radius: 22).fill(C.surface2))
                .overlay(TopRounded(radius: 22).stroke(C.border))
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .onAppear { draft = serverUrl }
    }

    private var webhookText: String {
        switch webhook {
        case .registered: "endpoint enregistré : \(webhookUrl ?? "")"
        case .forward: "renvoyés par la CLI (verifner listen --forward)"
        default: "aucun : lancez verifner listen --forward (voir le README)"
        }
    }

    private var nfcHint: String {
        let policy = switch nfc {
        case .required: "Pas de puce, pas de vérification : un téléphone sans NFC s’arrête."
        case .optional: "Passeport et carte biométrique : la puce est lue si le téléphone peut, sinon on continue sans."
        case .off: "Photos seulement."
        }
        return nfcBuilt || nfc == .off ? policy
            : policy + " Cette version n’a pas de lecteur : VERIFNER_NFC = YES dans Config/Example.xcconfig (voir le README)."
    }

    private func apply() {
        let url = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        editing = false
        guard !url.isEmpty else { return draft = serverUrl }
        serverUrl = url
        draft = url
    }

    private func label(_ text: String) -> some View {
        T(text, size: 13, weight: .semibold, color: C.mid).padding(.top, 6)
    }

    private func hint(_ text: String) -> some View {
        T(text, size: 12, color: C.soft, height: 17)
    }
}

private struct Node: View {
    var icon: Ic
    var label: String
    var on: Bool

    var body: some View {
        VStack(spacing: 6) {
            Glyph(icon, color: on ? C.ok : C.soft, size: 18)
                .frame(width: 42, height: 42)
                .background(RoundedRectangle(cornerRadius: 12).fill(on ? C.okBg : C.surface))
            T(label, size: 12, weight: .semibold, color: on ? C.text : C.soft)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) : \(on ? "fait" : "en attente")")
    }
}

private struct Line: View {
    var k: String
    var v: String
    var ok: Bool?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .kerning(0.5)
                .foregroundColor(C.soft)
            T(v, size: 13, color: ok == false ? C.bad : C.mid)
        }
    }
}

private struct Entry: View {
    var e: LogEntry

    var body: some View {
        let (name, color) = actor(e.actor)
        HStack(alignment: .top, spacing: 8) {
            T(time(e.at), size: 11, color: C.soft, mono: true)
                .frame(width: 58, alignment: .leading)
                .padding(.top, 2)
            Circle().fill(color).frame(width: 6, height: 6).padding(.top, 7)
            VStack(alignment: .leading, spacing: 2) {
                (Text(name + " ").fontWeight(.semibold).foregroundColor(color) + Text(e.title).foregroundColor(C.text))
                    .font(.system(size: 13))
                if let detail = e.detail {
                    T(detail, size: 12, color: C.soft)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// A rectangle with its top corners rounded.
private struct TopRounded: Shape {
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(UIBezierPath(roundedRect: rect, byRoundingCorners: [.topLeft, .topRight],
                          cornerRadii: CGSize(width: radius, height: radius)).cgPath)
    }
}
