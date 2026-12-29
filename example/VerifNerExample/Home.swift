// The account screen. Everything on it comes from the server: the app never
// decides that someone is verified.
import SwiftUI

struct Home: View {
    var status: AccountStatus?
    var online: Bool
    var serverUrl: String
    var starting: Bool
    var error: String?
    var onVerify: () -> Void
    var onOpenDev: () -> Void

    var body: some View {
        let verified = status == .verified
        let canStart = status == .unverified || status == .rejected
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack {
                        (Text("nafa") + Text(".").foregroundColor(C.accent))
                            .font(.system(size: 24, weight: .bold))
                            .kerning(-0.4)
                            .foregroundColor(C.text)
                        Spacer()
                        if let status { StatusBadge(status: status) }
                    }
                    .frame(height: 44)

                    balance(verified: verified)

                    if verified {
                        VStack(alignment: .leading, spacing: 4) {
                            title("Tout est débloqué")
                            Feature(icon: .send, title: "Virements", sub: "Vers un compte ou un numéro")
                            Feature(icon: .cash, title: "Retrait en agence", sub: "Avec votre pièce d’identité")
                            Feature(icon: .card, title: "Carte virtuelle", sub: "Pour payer en ligne")
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            title("Activez votre compte")
                            Step(state: .done, title: "Numéro de téléphone confirmé")
                            Step(state: stepState, title: "Vérifier votre identité", number: 2, sub: stepSub)
                            Step(state: .todo, title: "Virements et carte débloqués", number: 3)
                        }
                    }
                }
                .padding(EdgeInsets(top: 12, leading: 20, bottom: 20, trailing: 20))
            }

            VStack(spacing: 10) {
                if !online {
                    HStack(spacing: 8) {
                        Glyph(.alert, color: C.bad, size: 16)
                        T("Serveur de démo injoignable : \(serverUrl)", size: 13)
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(C.badBg))
                }
                if let error {
                    T(error, size: 13, color: C.bad)
                        .multilineTextAlignment(.center)
                }
                if canStart {
                    NafaButton(status == .rejected ? "Réessayer" : "Vérifier mon identité",
                               busy: starting, disabled: !online, action: onVerify)
                }
                NafaButton("Mode test · Panneau développeur", kind: .ghost, action: onOpenDev)
            }
            .padding(EdgeInsets(top: 0, leading: 20, bottom: 8, trailing: 20))
        }
    }

    private var stepState: StepState {
        switch status {
        case .pending, .review: .busy
        case .rejected: .failed
        default: .current
        }
    }

    private var stepSub: String {
        switch status {
        case .pending: "Envoyée. Votre compte se met à jour dès que la réponse arrive."
        case .review: "Un membre de l’équipe examine vos documents."
        case .rejected: "Nous n’avons pas pu confirmer votre identité. Vous pouvez réessayer."
        default: "Une pièce d’identité et un selfie"
        }
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 22, weight: .bold))
            .kerning(-0.4)
            .foregroundColor(C.text)
    }

    private func balance(verified: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                T("Solde", size: 13, color: C.mid)
                Spacer()
                if !verified {
                    T("Compte limité", size: 12, weight: .semibold, color: C.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .overlay(Capsule().strokeBorder(C.accent))
                }
            }
            (Text("125 000 ").font(.system(size: 36, weight: .bold)).kerning(-1).foregroundColor(C.text)
                + Text("FCFA").font(.system(size: 18, weight: .medium)).foregroundColor(C.mid))
            if verified {
                HStack(spacing: 10) {
                    NafaButton("Envoyer") {}
                    NafaButton("Retirer", kind: .outline) {}
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20).fill(C.surface))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(C.border))
    }
}

enum StepState { case done, current, busy, failed, todo }

private struct Step: View {
    var state: StepState
    var title: String
    var number: Int?
    var sub: String?

    var body: some View {
        HStack(spacing: 14) {
            dot
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: state == .todo ? .regular : .semibold))
                    .strikethrough(state == .done, color: C.mid)
                    .foregroundColor(state == .done ? C.mid : state == .todo ? C.soft : C.text)
                if let sub {
                    T(sub, size: 13, color: C.mid, height: 18)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
    }

    @ViewBuilder private var dot: some View {
        let current = state == .current
        ZStack {
            switch state {
            case .done:
                Circle().fill(C.okBg)
                Glyph(.check, color: C.ok, size: 16)
            case .busy:
                Circle().fill(C.infoBg)
                Spinner(color: C.info, size: 16)
            case .failed:
                Circle().fill(C.badBg)
                Glyph(.close, color: C.bad, size: 15)
            case .current, .todo:
                Circle().strokeBorder(current ? C.accent : C.line, lineWidth: 2)
                T("\(number ?? 0)", size: 13, weight: .bold, color: current ? C.accent : C.soft)
            }
        }
        .frame(width: 32, height: 32)
    }
}

private struct Feature: View {
    var icon: Ic
    var title: String
    var sub: String

    var body: some View {
        HStack(spacing: 14) {
            Glyph(icon, color: C.accent, size: 16)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 10).fill(C.surface))
            VStack(alignment: .leading, spacing: 2) {
                T(title, weight: .semibold)
                T(sub, size: 13, color: C.mid, height: 18)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
    }
}
