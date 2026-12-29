import SwiftUI
import UIKit

// Kept identical to the Flutter SDK (lib/src/ui/screens.dart, and the flip
// and selfie tips screens and `_docsFor` of lib/src/ui/verifner_flow.dart)
// and the React Native SDK (src/ui/VerifNerFlow.tsx).
//
// The flow's screens, as in @verifner/web: welcome, which document, how to
// prepare it, the check of each photo, sending and the result. Every screen
// says what to do in one sentence, and every error says what to do next.
// Screens take plain values and callbacks and know nothing of the flow;
// what they decide (texts, which button leads, which line shows) is in the
// pure functions next to each, which the tests read.

// ── 1. Welcome ────────────────────────────────────────────────────────────

/// The welcome screen's words: the organisation's own texts (Entreprise
/// branding) when it set them, else VerifNer's.
struct WelcomeTexts: Equatable {
    /// The title.
    let title: String
    /// The line under it.
    let help: String
    /// The start button.
    let start: String
}

/// The welcome screen's words for `brand` in `lang`.
func welcomeTexts(_ brand: Branding?, _ lang: Lang) -> WelcomeTexts {
    WelcomeTexts(
        title: Copy.welcomeTitle.of(lang, override: brand?.welcomeTitle),
        help: Copy.welcomeHelp.of(lang, override: brand?.welcomeHelp),
        start: Copy.start.of(lang, override: brand?.start)
    )
}

/// A test session says so, with a badge by the language switch; nothing
/// shows before the session is known.
func showsTestBadge(_ mode: SessionMode?) -> Bool {
    mode == .test
}

/// The language switch: the language shown on the pill, and what VoiceOver
/// says (the language it switches to).
func languageSwitch(_ lang: Lang) -> (code: String, label: String) {
    lang == .fr ? ("FR", "English") : ("EN", "Français")
}

/// A step of the welcome screen's list.
struct WelcomeStep: Equatable {
    /// Its icon.
    let icon: String
    /// The step.
    let title: Copy
    /// The line under it.
    let sub: Copy
}

/// What is about to happen: the document, then the selfie when there is
/// one.
func welcomeSteps(selfie: Bool) -> [WelcomeStep] {
    var steps = [WelcomeStep(icon: VnIcons.card, title: .stepDoc, sub: .stepDocSub)]
    if selfie { steps.append(WelcomeStep(icon: VnIcons.face, title: .stepSelfie, sub: .stepSelfieSub)) }
    return steps
}

/// The first screen: what is about to happen, the consent, and the
/// language switch.
///
/// The flow passes the session's `mode` (nil until known), whether the
/// organisation allows `training`, its `brand` (logo, texts, name, privacy
/// link), and whether a `selfie` is taken; `onLang` switches between French
/// and English (the flow keeps the language), `onStart` goes on. The
/// consent link opens through the scope's `links`.
struct Welcome: View {
    /// The session's mode, once known; test shows a badge.
    let mode: SessionMode?
    /// The organisation lets VerifNer keep photos to improve its models.
    let training: Bool
    /// The console's branding (Entreprise).
    let brand: Branding?
    /// A selfie is part of it.
    let selfie: Bool
    /// Switch between French and English.
    let onLang: () -> Void
    /// Go.
    let onStart: () -> Void

    @Environment(\.flow) private var flow

    var body: some View {
        let p = flow.palette
        let texts = welcomeTexts(brand, flow.lang)
        let steps = welcomeSteps(selfie: selfie)
        Screen(share: 0, end: AnyView(end(p)), center: true) {
            Logo(uri: brand?.logo, name: brand?.appName)
            Headline(title: texts.title, help: texts.help)
            HStack(spacing: 8) {
                Ico(VnIcons.clock, width: 17, color: p.mid)
                Txt(flow.t(.duration), size: 15, weight: .semibold, color: p.mid)
            }
            .padding(.horizontal, 14)
            .frame(height: 36)
            .overlay(Capsule().strokeBorder(p.border.color, lineWidth: 1))
            .padding(.top, 18)
            VStack(spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.offset) { item in
                    step(item.element, last: item.offset == steps.count - 1, p)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 28)
        } foot: {
            Consent(training: training, brand: brand)
            ActionButton(label: texts.start, onTap: onStart)
        }
    }

    private func end(_ p: Palette) -> some View {
        let lang = languageSwitch(flow.lang)
        return HStack(spacing: 8) {
            if showsTestBadge(mode) {
                Txt(flow.t(.testMode).uppercased(), size: 12, weight: .bold, color: p.warn, letterSpacing: 0.7)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(p.warnTint.color))
            }
            Tap(onTap: onLang, label: lang.label, pressedScale: 0.97) {
                HStack(spacing: 6) {
                    Ico(VnIcons.globe, width: 17)
                    Txt(lang.code, size: 14, weight: .semibold)
                }
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(Capsule().fill(p.bg.color))
                .overlay(Capsule().strokeBorder(p.border.color, lineWidth: 1))
            }
        }
    }

    private func step(_ s: WelcomeStep, last: Bool, _ p: Palette) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 0) {
                Ico(s.icon, width: 24, color: p.acc)
                    .frame(width: 48, height: 48)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(p.accTint.color))
                if !last {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(p.border.color)
                        .frame(width: 2)
                        .frame(maxHeight: .infinity)
                        .padding(.top, 2)
                        .padding(.bottom, 4)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Txt(flow.t(s.title), size: 18, weight: .bold)
                Txt(flow.t(s.sub), size: 15.5, color: p.mid)
            }
            .padding(.top, 2)
            .padding(.bottom, last ? 0 : 22)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // The line runs the height of the row, as Flutter's IntrinsicHeight.
        .fixedSize(horizontal: false, vertical: true)
    }
}

// ── 2. Which document ─────────────────────────────────────────────────────

/// The card's description: what this country's card is called, and that
/// both sides are photographed.
func cardSub(_ kind: CardKind?) -> Copy {
    switch kind {
    case .aes: .cniSubAes
    case .ecowas: .cniSubEcowas
    case .ghana: .cniSubGhana
    case .ner, nil: .cniSub
    }
}

/// What the picker offers for a country, in the order shown: its card, its
/// paper card (Niger), then the passport; `only` is the document the session
/// or the options fixed. The flow's (Flutter's `_docsFor`).
func documentsOffered(_ code: String, only: DocumentType?) -> [DocumentType] {
    let card = cardOf(code)
    var docs: [DocumentType] = []
    if card != nil && only != .passport { docs.append(.cni) }
    if card != nil && hasPaperCard(code) && only != .passport { docs.append(.cniOld) }
    if only != .cni { docs.append(.passport) }
    return docs
}

/// A document as the picker shows it.
struct DocumentChoice: Equatable {
    /// Its icon.
    let icon: String
    /// Its name.
    let title: Copy
    /// The line under it.
    let sub: Copy
}

/// How the picker shows `doc` for the country whose card is `card`.
func documentChoice(_ doc: DocumentType, card: CardKind?) -> DocumentChoice {
    switch doc {
    case .cni: DocumentChoice(icon: VnIcons.card, title: .cni, sub: cardSub(card))
    case .cniOld: DocumentChoice(icon: VnIcons.passport, title: .cniOld, sub: .cniOldSub)
    case .passport: DocumentChoice(icon: VnIcons.passport, title: .passport, sub: .passportSub)
    }
}

/// The country's card is not read yet: the picker says only the passport
/// is, unless a passport was asked for anyway.
func showsPassportOnly(_ country: String, documentType: DocumentType?) -> Bool {
    cardOf(country) == nil && documentType != .passport
}

/// What VoiceOver says on the country row that opens the picker.
func countryRowLabel(_ country: String, _ lang: Lang) -> String {
    "\(Copy.countryLabel.of(lang)) : \(countryName(country, lang)). \(Copy.countryChange.of(lang))"
}

/// The issuing country and the document.
///
/// The flow passes the progress (`share`), the back button (`onBack`), the
/// document chosen (`doc`) and those offered for the country (`docs`,
/// `documentsOffered`), the alpha-3 `country`, the flags' base URL (`flags`),
/// `passportOnly` (`showsPassportOnly`) and `training`; `onCountry` opens the
/// picker (nil when only one country is offered), `onPick` gets the document
/// tapped, `onContinue` goes on.
struct ChooseDocument: View {
    /// Progress, 0 to 100.
    let share: Int
    /// The back button.
    var onBack: (() -> Void)?
    /// The document chosen.
    let doc: DocumentType
    /// The documents offered for the country, in order.
    let docs: [DocumentType]
    /// Alpha-3.
    let country: String
    /// Base URL of the flags, or nil.
    let flags: String?
    /// Opens the country list; nil when there is only one country.
    var onCountry: (() -> Void)?
    /// The country's card is not read yet: say so.
    let passportOnly: Bool
    /// The privacy line mentions training.
    let training: Bool
    /// A document was tapped.
    let onPick: (DocumentType) -> Void
    /// Go on.
    let onContinue: () -> Void

    @Environment(\.flow) private var flow

    var body: some View {
        let p = flow.palette
        let radius: CGFloat = p.radius == 4 ? 4 : 14
        let card = cardOf(country)
        Screen(share: Double(share), onBack: onBack, title: flow.t(.docTitle), help: flow.t(.docHelp)) {
            SectionLabel(flow.t(.countryLabel))
            if let onCountry {
                Tap(onTap: onCountry, label: countryRowLabel(country, flow.lang), pressedOpacity: 0.8) {
                    countryRow(p, radius)
                }
            } else {
                countryRow(p, radius)
            }
            SectionLabel(flow.t(.typeLabel))
            VStack(spacing: 10) {
                ForEach(docs, id: \.self) { d in
                    option(d, documentChoice(d, card: card), p, radius)
                }
            }
            if passportOnly {
                Txt(flow.t(.passportOnly), size: 15, color: p.mid, align: .center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 18)
            }
        } foot: {
            Privacy(training: training)
            ActionButton(label: flow.t(.continue), onTap: onContinue)
        }
    }

    private func countryRow(_ p: Palette, _ radius: CGFloat) -> some View {
        HStack(spacing: 14) {
            Flag(code: country, base: flags, size: 28)
            Txt(countryName(country, flow.lang), size: 17, weight: .bold, maxLines: 1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if onCountry != nil {
                Txt(flow.t(.countryChange), size: 15, weight: .semibold, color: p.acc)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(p.surface.color))
    }

    private func option(_ d: DocumentType, _ c: DocumentChoice, _ p: Palette, _ radius: CGFloat) -> some View {
        let on = doc == d
        let title = flow.t(c.title), sub = flow.t(c.sub)
        return Tap(onTap: { onPick(d) }, label: "\(title). \(sub)", pressedScale: 0.99, selected: on) {
            HStack(spacing: 14) {
                Ico(c.icon, width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Txt(title, size: 17, weight: .bold)
                    Txt(sub, size: 14.5, color: p.mid)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ZStack {
                    Circle().strokeBorder((on ? p.acc : p.soft).color, lineWidth: 2)
                    if on {
                        Circle().fill(p.acc.color).frame(width: 12, height: 12)
                    }
                }
                .frame(width: 24, height: 24)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill((on ? p.accTint : p.surface).color))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(on ? p.acc.color : Color.clear, lineWidth: 1.5)
            )
        }
    }
}

// ── 3. How to prepare the document ────────────────────────────────────────

/// A tip: its icon and its line.
struct Tip: Equatable {
    /// The icon.
    let icon: String
    /// The line.
    let line: Copy
}

/// What the tips screen says for a document.
struct Preparation: Equatable {
    /// The line under the title.
    let help: Copy
    /// The camera button.
    let shoot: Copy
    /// The document's name on its pill.
    let name: Copy
    /// The document's icon on its pill.
    let icon: String
    /// The illustration.
    let art: DocumentArt
    /// The tips, in order.
    let tips: [Tip]
}

/// What the tips screen says for `doc`.
func preparation(_ doc: DocumentType) -> Preparation {
    let passport = doc == .passport
    let old = doc == .cniOld
    return Preparation(
        help: passport ? .prepHelpPassport : old ? .prepHelpOld : .prepHelpCni,
        shoot: passport ? .shootPassport : old ? .shootOld : .shootFront,
        name: passport ? .passport : old ? .cniOld : .cni,
        icon: passport || old ? VnIcons.passport : VnIcons.card,
        art: passport ? .passport : old ? .cniOld : .cni,
        tips: [
            Tip(icon: VnIcons.sun, line: .tipLight),
            // A passport or the paper card folds and is held in the hand.
            Tip(icon: VnIcons.flat, line: passport || old ? .tipHold : .tipFlat),
            Tip(icon: VnIcons.corners, line: .tipCorners),
            Tip(icon: VnIcons.sparkle, line: .tipGlare),
        ]
    )
}

/// The kit's `Tips` of a list of `Tip`.
private func tipItems(_ tips: [Tip]) -> [(icon: String, line: Copy)] {
    tips.map { ($0.icon, $0.line) }
}

/// Tips before the document photos.
///
/// The flow passes the progress (`share`), the back button (`onBack`), the
/// document (`doc`), the country (`country`, nil when a passport was asked
/// for and no country shown) and the flags' base URL; `onShoot` opens the
/// camera, `onUpload` the photo picker (nil hides the tile).
struct Prepare: View {
    /// Progress, 0 to 100.
    let share: Int
    /// The back button.
    var onBack: (() -> Void)?
    /// The document.
    let doc: DocumentType
    /// The country chosen; nil when a passport was asked for and no country
    /// shown.
    let country: String?
    /// Base URL of the flags, or nil.
    let flags: String?
    /// Open the camera.
    let onShoot: () -> Void
    /// Pick a photo instead; nil hides the tile.
    var onUpload: (() -> Void)?

    @Environment(\.flow) private var flow

    var body: some View {
        let p = flow.palette
        let prep = preparation(doc)
        Screen(share: Double(share), onBack: onBack, title: flow.t(.prepTitle), help: flow.t(prep.help)) {
            HStack(spacing: 10) {
                if let country {
                    pill(p) {
                        Flag(code: country, base: flags, size: 22)
                    } label: {
                        countryName(country, flow.lang)
                    }
                }
                pill(p) {
                    Ico(prep.icon, width: 22)
                } label: {
                    flow.t(prep.name)
                }
            }
            .padding(.top, 22)
            Illustration(documentIllustration(prep.art))
            Tips(items: tipItems(prep.tips))
            if let onUpload {
                UploadTile(onTap: onUpload)
            }
        } foot: {
            ActionButton(label: flow.t(prep.shoot), onTap: onShoot, icon: VnIcons.camera)
        }
    }

    private func pill<Icon: View>(
        _ p: Palette,
        @ViewBuilder icon: () -> Icon,
        label: () -> String
    ) -> some View {
        HStack(spacing: 10) {
            icon()
            Txt(label(), size: 15.5, weight: .semibold, maxLines: 1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: p.radius == 4 ? 4 : 12, style: .continuous).fill(p.surface.color))
    }
}

/// The dashed line around the gallery tile: grey on the theme.
func uploadDashColor(_ p: Palette) -> RGBA {
    p.dark ? RGBA(rgb: 0x4A505B) : RGBA(rgb: 0xB7B7B7)
}

/// « Importer une photo » instead of the camera.
struct UploadTile: View {
    /// Pick a photo.
    let onTap: () -> Void

    @Environment(\.flow) private var flow

    var body: some View {
        let p = flow.palette
        let radius: CGFloat = p.radius == 4 ? 4 : 14
        Tap(onTap: onTap, pressedScale: 0.99) {
            HStack(spacing: 14) {
                Ico(VnIcons.upload, width: 22)
                    .frame(width: 48, height: 48)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(p.surface.color))
                VStack(alignment: .leading, spacing: 1) {
                    Txt(flow.t(.uploadTile), size: 17, weight: .bold)
                    Txt(flow.t(.uploadSub), size: 14.5, color: p.mid)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .overlay(
                // Dashes of 5 with gaps of 4, as Flutter's painter.
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(uploadDashColor(p).color, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            )
        }
        .padding(.top, 14)
    }
}

// ── 4. The back of a card, and the selfie ─────────────────────────────────

/// « Retournez la carte »: before the back of a card.
///
/// The flow passes the progress (`share`) and the back button (`onBack`);
/// `onShoot` opens the camera on the back, `onUpload` the photo picker (nil
/// hides the tile).
struct Flip: View {
    /// Progress, 0 to 100.
    let share: Int
    /// The back button.
    var onBack: (() -> Void)?
    /// Open the camera.
    let onShoot: () -> Void
    /// Pick a photo instead; nil hides the tile.
    var onUpload: (() -> Void)?

    @Environment(\.flow) private var flow

    var body: some View {
        Screen(share: Double(share), onBack: onBack, title: flow.t(.flipTitle), help: flow.t(.flipHelp)) {
            Illustration(flipIllustration)
            Illustration(documentIllustration(.back))
            if let onUpload {
                UploadTile(onTap: onUpload)
            }
        } foot: {
            ActionButton(label: flow.t(.shootBack), onTap: onShoot, icon: VnIcons.camera)
        }
    }
}

/// The selfie's tips, in order.
let selfieTips = [
    Tip(icon: VnIcons.sun, line: .tipFaceLight),
    Tip(icon: VnIcons.glasses, line: .tipNoGlasses),
    Tip(icon: VnIcons.user, line: .tipAlone),
    Tip(icon: VnIcons.eye, line: .tipLook),
]

/// Tips before the selfie.
///
/// The flow passes the progress (`share`), the back button (`onBack`) and
/// `training` for the privacy line; `onShoot` opens the front camera.
struct SelfieTips: View {
    /// Progress, 0 to 100.
    let share: Int
    /// The back button.
    var onBack: (() -> Void)?
    /// The privacy line mentions training.
    let training: Bool
    /// Open the camera.
    let onShoot: () -> Void

    @Environment(\.flow) private var flow

    var body: some View {
        Screen(share: Double(share), onBack: onBack, title: flow.t(.selfieTitle), help: flow.t(.selfieHelp)) {
            Illustration(selfieIllustration)
            Tips(items: tipItems(selfieTips))
        } foot: {
            Privacy(training: training)
            ActionButton(label: flow.t(.takeSelfie), onTap: onShoot, icon: VnIcons.camera)
        }
    }
}

// ── 5. Check the photo ────────────────────────────────────────────────────

/// The photo check runs for a document side when the flow has one, never
/// for the selfie.
func runsPrecheck(hasCheck: Bool, side: Side?) -> Bool {
    hasCheck && side != nil
}

/// The line under the photo.
enum ReviewNote: Equatable {
    /// Waiting for the photo check.
    case checking
    /// The check found nothing to correct.
    case ok
    /// What to correct.
    case warn(Copy)
}

/// The line under the photo: the check under way, its answer for a
/// document side, or nothing (no check, or no answer).
func reviewNote(waiting: Bool, check: PrecheckAnswer?, side: Side?) -> ReviewNote? {
    if waiting { return .checking }
    guard let check, let side else { return nil }
    guard let message = precheckMessage(check, side) else { return .ok }
    return .warn(message)
}

/// A warning makes « Reprendre » the primary button; confirming still
/// works.
func retakeIsPrimary(waiting: Bool, check: PrecheckAnswer?) -> Bool {
    !waiting && check != nil && check != .ok
}

/// The reminders under the photo: the selfie's (with the head turn when it
/// was done), or a document's.
func reviewChecks(side: Side?, moved: Bool) -> [Copy] {
    guard side == nil else { return [.chkSharp, .chkCorners, .chkGlare] }
    return moved ? [.chkFace, .chkAlone, .chkMoved] : [.chkFace, .chkAlone]
}

/// The photo's box: its own shape when its size is known, else 4:3.
func reviewAspect(_ image: ImageFile) -> CGFloat {
    guard let w = image.width, let h = image.height, w > 0, h > 0 else { return 4 / 3 }
    return CGFloat(w) / CGFloat(h)
}

/// The photo just taken, what the photo check said about it, retake or
/// confirm.
///
/// The flow passes the progress (`share`), the document `side` (nil for the
/// selfie), the `image`, `moved` (the selfie came with the head-turn
/// challenge) and `precheck`, the photo check, asked once per photo (nil
/// skips it; the flow should key the screen by the image, `.id(image.url)`);
/// `onRetake` and `onConfirm` are the two buttons. No back button: the
/// flow's back gesture retakes.
struct Review: View {
    /// Progress, 0 to 100.
    let share: Int
    /// The document side; nil for the selfie.
    let side: Side?
    /// The photo.
    let image: ImageFile
    /// The selfie came with the head-turn challenge.
    let moved: Bool
    /// The photo check; nil skips it.
    let precheck: (@MainActor () async -> PrecheckAnswer?)?
    /// Take it again.
    let onRetake: () -> Void
    /// Keep it.
    let onConfirm: () -> Void

    @Environment(\.flow) private var flow
    /// Waiting for the photo check.
    @State private var waiting: Bool
    /// What it said; nil: nothing to say.
    @State private var check: PrecheckAnswer?

    init(
        share: Int,
        side: Side?,
        image: ImageFile,
        moved: Bool,
        precheck: (@MainActor () async -> PrecheckAnswer?)?,
        onRetake: @escaping () -> Void,
        onConfirm: @escaping () -> Void
    ) {
        self.share = share
        self.side = side
        self.image = image
        self.moved = moved
        self.precheck = precheck
        self.onRetake = onRetake
        self.onConfirm = onConfirm
        _waiting = State(initialValue: runsPrecheck(hasCheck: precheck != nil, side: side))
    }

    var body: some View {
        let p = flow.palette
        let primaryRetake = retakeIsPrimary(waiting: waiting, check: check)
        let note = reviewNote(waiting: waiting, check: check, side: side)
        Screen(share: Double(share), title: flow.t(.reviewTitle), help: flow.t(.reviewHelp)) {
            PhotoView(image: image, label: flow.t(.reviewTitle))
                .aspectRatio(reviewAspect(image), contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: 300)
                .background(Color.black)
                .clipShape(RoundedRectangle(cornerRadius: p.radius == 4 ? 4 : 16, style: .continuous))
                .frame(maxWidth: .infinity)
                .padding(.top, 20)
            if let note {
                noteView(note, p)
            }
            Tips(items: reviewChecks(side: side, moved: moved).map { (VnIcons.check, $0) }, remind: true)
        } foot: {
            HStack(spacing: 12) {
                ActionButton(label: flow.t(.retake), onTap: onRetake, primary: primaryRetake)
                ActionButton(label: flow.t(.confirm), onTap: onConfirm, primary: !primaryRetake)
            }
        }
        .task {
            // Once per photo; a check cut short by leaving the screen runs
            // again when it comes back.
            guard waiting, let precheck else { return }
            let answer = await precheck()
            guard !Task.isCancelled else { return }
            check = answer
            waiting = false
        }
        .onChange(of: note) { new in
            // Said as it arrives, as Flutter's live region.
            guard let new, new != .checking else { return }
            UIAccessibility.post(notification: .announcement, argument: noteText(new))
        }
    }

    private func noteText(_ note: ReviewNote) -> String {
        switch note {
        case .checking: flow.t(.pcChecking)
        case .ok: flow.t(.pcOk)
        case let .warn(c): flow.t(c)
        }
    }

    @ViewBuilder
    private func noteView(_ note: ReviewNote, _ p: Palette) -> some View {
        switch note {
        case .checking:
            Note(color: p.surface, text: noteText(note), textColor: p.mid) {
                Spinner(size: 24)
            }
        case .ok, .warn:
            let ok = note == .ok
            Note(color: ok ? p.okTint : p.warnTint, text: noteText(note), textColor: ok ? p.ok : p.warn) {
                Ico(ok ? VnIcons.check : VnIcons.alert, width: 16, color: RGBA(rgb: 0xFFFFFF))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill((ok ? p.ok : p.warn).color))
            }
        }
    }
}

/// The photo check's line: an icon and a sentence on a wash.
private struct Note<Icon: View>: View {
    let color: RGBA
    let text: String
    let textColor: RGBA
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        HStack(spacing: 12) {
            icon()
            Txt(text, size: 15.5, weight: .semibold, color: textColor, height: 21)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(color.color))
        .accessibilityElement(children: .combine)
        .padding(.top, 16)
    }
}

/// Between the shutter and the review: the photo being cut and scaled.
///
/// The flow passes the progress of the photo's step (`share`).
struct Processing: View {
    /// Progress, 0 to 100.
    let share: Int

    var body: some View {
        Screen(share: Double(share), middle: true) {
            Spinner()
        }
    }
}

// ── 8. Sending ────────────────────────────────────────────────────────────

/// Where a line of the sending screen stands.
enum SendState: Sendable, Equatable {
    /// Not yet.
    case todo
    /// Under way.
    case now
    /// Done.
    case done
}

/// The two lines of the sending screen: the photos, then the analysis,
/// which starts once every byte is sent.
func sendingStates(progress: Double) -> (photos: SendState, analysis: SendState) {
    progress >= 1 ? (.done, .now) : (.now, .todo)
}

/// The line under them while waiting before another try; nil when not.
func retryLine(_ retrying: RetryReason?) -> Copy? {
    switch retrying {
    case .busy: .busy
    case .network: .network
    case nil: nil
    }
}

/// The photos on their way: the share sent, then the analysis.
///
/// The flow passes the share sent (`progress`, 0 to 1) and, while it waits
/// before another try, why (`retrying`). No action: the flow's back does
/// nothing here.
struct Sending: View {
    /// Share sent, 0 to 1.
    let progress: Double
    /// Waiting before another try, and why.
    var retrying: RetryReason?

    @Environment(\.flow) private var flow

    var body: some View {
        let p = flow.palette
        let states = sendingStates(progress: progress)
        Screen(share: 100, hideBar: true, middle: true) {
            Spinner()
            Spacer().frame(height: 24)
            Headline(title: flow.t(.sending), help: flow.t(.sendingHelp))
            GeometryReader { box in
                ZStack(alignment: .leading) {
                    Capsule().fill(p.border.color)
                    Capsule().fill(p.acc.color).frame(width: box.size.width * CGFloat(min(max(progress, 0), 1)))
                }
            }
            .frame(maxWidth: 320)
            .frame(height: 6)
            .padding(.top, 28)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 14) {
                row(.sendPhotos, states.photos, p)
                row(.analyse, states.analysis, p)
            }
            .padding(.top, 24)
            if let line = retryLine(retrying) {
                Txt(flow.t(line), size: 15, color: p.warn, align: .center)
                    .padding(.top, 18)
            }
        }
    }

    private func row(_ label: Copy, _ state: SendState, _ p: Palette) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(state == .done ? p.ok.color : Color.clear)
                Circle().strokeBorder(
                    (state == .todo ? p.border : state == .now ? p.acc : p.ok).color,
                    lineWidth: 2
                )
                if state == .done {
                    Ico(VnIcons.check, width: 14, color: RGBA(rgb: 0xFFFFFF))
                }
            }
            .frame(width: 24, height: 24)
            Txt(flow.t(label), size: 16, weight: .semibold, color: state == .todo ? p.soft : p.text)
        }
    }
}

// ── 9. Result ─────────────────────────────────────────────────────────────

/// What the last screen shows.
struct ResultLook: Equatable {
    /// The disc's colours.
    let tone: Tone
    /// The disc's icon.
    let icon: String
    /// The title.
    let title: Copy
    /// The line under it, `{app}` filled.
    let help: String
}

/// The last screen: only that the photos were sent, unless the app asks
/// for the verdict and it came back (verified, in review, not confirmed;
/// never the reasons). An organisation's name says who will answer.
func resultLook(_ result: VerificationResult?, showVerdict: Bool, appName: String?, lang: Lang) -> ResultLook {
    // Without the answer there is no verdict to show, only that it was sent.
    let (tone, icon, title, help): (Tone, String, Copy, Copy) = {
        guard showVerdict, let result else { return (.ok, VnIcons.check, .doneTitle, .doneHelp) }
        switch result.verdict {
        case .verified: return (.ok, VnIcons.check, .verified, .verifiedHelp)
        case .review: return (.warn, VnIcons.hourglass, .review, .reviewHint)
        case .rejected: return (.bad, VnIcons.alert, .rejected, .rejectedHelp)
        // A verdict this version does not know: only say it was sent.
        case .unknown: return (.ok, VnIcons.check, .doneTitle, .doneHelp)
        }
    }()
    let app = appName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let text = help == .doneHelp && !app.isEmpty ? Copy.doneHelpApp.of(lang, app: app) : help.of(lang)
    return ResultLook(tone: tone, icon: icon, title: title, help: text)
}

/// The end: sent, or the verdict without its reasons when the app asks.
///
/// The flow passes the `result` (nil when the answer was lost but the
/// photos went through), `showVerdict` and the organisation's `appName`;
/// `onClose` shows the close button (nil: none, the app closes the flow).
struct ResultScreen: View {
    /// Nil when the answer was lost (the photos went through).
    let result: VerificationResult?
    /// Show verified / in review / not confirmed.
    let showVerdict: Bool
    /// The organisation's public name.
    var appName: String?
    /// The close button; nil hides it.
    var onClose: (() -> Void)?

    @Environment(\.flow) private var flow

    var body: some View {
        let look = resultLook(result, showVerdict: showVerdict, appName: appName, lang: flow.lang)
        Screen(share: 100, hideBar: true, middle: true) {
            Disc(xml: look.icon, tone: look.tone)
            Headline(title: flow.t(look.title), help: look.help)
        } foot: {
            if let onClose {
                ActionButton(label: flow.t(.close), onTap: onClose, primary: false)
            }
        }
    }
}

// ── Errors ────────────────────────────────────────────────────────────────

/// The error disc: the retry arrows when the person can try again here,
/// else the alert.
func errorIcon(_ failure: Failure) -> String {
    failure.retry != nil ? VnIcons.retry : VnIcons.alert
}

/// A refused camera offers the app's settings.
func offersSettings(_ failure: Failure) -> Bool {
    failure.code == "camera_denied"
}

/// An error: what happened and what to do next.
///
/// The flow passes the `failure` (`failureFor`); `onRetry` is the retry
/// button, shown when the failure has a retry action (the flow does what
/// `failure.retry` says), `onSettings` opens the app's settings
/// (`offersSettings`: the camera was refused; nil hides it), `onClose` the
/// close button (nil hides it).
struct ErrorScreen: View {
    /// What happened.
    let failure: Failure
    /// The retry button, when the failure has one.
    let onRetry: () -> Void
    /// Open the app's settings (the camera was refused).
    var onSettings: (() -> Void)?
    /// The close button; nil hides it.
    var onClose: (() -> Void)?

    @Environment(\.flow) private var flow

    var body: some View {
        Screen(share: 0, hideBar: true, middle: true) {
            Disc(xml: errorIcon(failure), tone: .bad)
            Headline(title: flow.t(failure.title), help: flow.t(failure.text))
        } foot: {
            if failure.retry != nil {
                ActionButton(label: flow.t(.retry), onTap: onRetry, icon: VnIcons.retry)
            }
            if let onSettings {
                ActionButton(label: flow.t(.openSettings), onTap: onSettings, primary: false)
            }
            if let onClose {
                ActionButton(label: flow.t(.close), onTap: onClose, primary: false)
            }
        }
    }
}
