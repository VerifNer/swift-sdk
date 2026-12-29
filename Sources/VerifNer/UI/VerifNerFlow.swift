import Foundation
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// Kept identical to the Flutter SDK (lib/src/ui/verifner_flow.dart, with the
// exports of lib/verifner_flutter.dart) and the React Native SDK
// (src/ui/VerifNerFlow.tsx, `VerifNerFlowProps`).
//
// The capture flow an app puts on a screen. The app never holds a secret:
// its server opened a session with the secret key and passed the app
// `{ id, client_token }`; everything here uploads with that alone.
//
//   VerifNerFlow(sessionId: id, clientToken: token,
//                onComplete: { _ in … }, onExit: { dismiss() })
//
// The screens follow @verifner/web: welcome, document, how to prepare it,
// the camera, a check of each photo, the selfie, then sending. `FlowModel`
// holds the state machine (where the flow is, what it keeps, what it sends)
// and is tested without views; `VerifNerFlow` draws what it says.
//
// Unlike the Flutter SDK, whose app passes a picker, the gallery is the
// system's photo picker (`PHPickerViewController`, no photo library
// permission), copied into the SDK's folder; and a swipe from the left edge
// is the flow's back, as Android's back button is there.

// MARK: - Public API

/// An error screen was shown: `code` says why, `message` is what the person
/// read.
public struct VerifNerFlowError: Error, Sendable, Equatable, CustomStringConvertible {
    /// Why, e.g. `session_expired`, `network`, `camera_denied`.
    public let code: String
    /// What the person read, in the flow's language.
    public let message: String

    /// An error screen was shown.
    public init(code: String, message: String) {
        self.code = code
        self.message = message
    }

    public var description: String { "VerifNerFlowError(\(code))" }
}

/// How the flow looks and what it asks for. Every field has a default.
public struct VerifNerFlowOptions: Sendable {
    /// The language shown first. The person can switch between French and
    /// English in the flow; a new value from the app switches it too.
    public var lang: Lang
    /// Skip the document picker.
    public var documentType: DocumentType?
    /// Ask for a selfie, compared with the document's portrait.
    public var selfie: Bool
    /// `.auto` follows the phone's setting.
    public var theme: ThemeChoice
    /// The flow in the app's colours and fonts. Free on every plan. The
    /// logo, texts and button shape come from the console's branding
    /// (Entreprise).
    public var appearance: Appearance?
    /// Show the person the verdict at the end, without its reasons. Default
    /// false: they see "verification sent" and your server decides what
    /// comes next.
    public var showVerdict: Bool
    /// Documents take themselves once the view is sharp and steady. Default
    /// false: the person taps the shutter, which lights up when the view is
    /// right.
    public var autoCapture: Bool
    /// Check each document photo with VerifNer's vision model and say what
    /// to fix before confirming. Advice only.
    public var precheck: Bool
    /// After the selfie, ask the person to turn their head left and right in
    /// a random order and send the small frames taken meanwhile, so the API
    /// adds its liveness check. About six seconds; needs the selfie.
    public var liveness: Bool
    /// The selfie's face detector. A cascade that cannot load just drops the
    /// face checks.
    public var faceModel: FaceModel
    /// The issuing country picked at first, alpha-3 (`"SEN"`) or alpha-2.
    /// Default Niger when offered, else the first of `countries`.
    public var country: String?
    /// The countries the person may choose from, alpha-3 or alpha-2.
    /// Default every country. A passport is offered for each; an identity
    /// card only where VerifNer reads it. With one country the picker is not
    /// shown.
    public var countries: [String]?
    /// Base URL of the round flags (`<url>/sn.svg`), or nil for the country
    /// code instead.
    public var flagsUrl: URL?
    /// After the document photos, read the document's chip over NFC and
    /// send it with them. Needs `chipReader` (docs/nfc.md).
    public var nfc: NfcPolicy
    /// The chip reader, `NFCChipReader()` from the `VerifNerNFC` product.
    /// Without one, the phone counts as having no reader: an optional chip
    /// step is skipped, a required one says the verification cannot go on.
    public var chipReader: (any ChipReading)?
    /// Offer a photo from the phone's library for the document (never the
    /// selfie), through the system's picker: no permission is asked. The
    /// flow works on a copy and deletes it.
    public var gallery: Bool

    /// How the flow looks and what it asks for.
    public init(
        lang: Lang = .fr,
        documentType: DocumentType? = nil,
        selfie: Bool = true,
        theme: ThemeChoice = .auto,
        appearance: Appearance? = nil,
        showVerdict: Bool = false,
        autoCapture: Bool = false,
        precheck: Bool = true,
        liveness: Bool = true,
        faceModel: FaceModel = .builtin,
        country: String? = nil,
        countries: [String]? = nil,
        flagsUrl: URL? = URL(string: "https://cdn.verifner.com/flags"),
        nfc: NfcPolicy = .off,
        chipReader: (any ChipReading)? = nil,
        gallery: Bool = false
    ) {
        self.lang = lang
        self.documentType = documentType
        self.selfie = selfie
        self.theme = theme
        self.appearance = appearance
        self.showVerdict = showVerdict
        self.autoCapture = autoCapture
        self.precheck = precheck
        self.liveness = liveness
        self.faceModel = faceModel
        self.country = country
        self.countries = countries
        self.flagsUrl = flagsUrl
        self.nfc = nfc
        self.chipReader = chipReader
        self.gallery = gallery
    }
}

/// The guided capture flow, to show full screen.
///
/// Give it the whole screen (`fullScreenCover`, or ``VerifNerViewController``
/// presented full screen), not inside a navigation stack or a scroll view:
/// it paints its own background, keeps clear of the bars, and handles back
/// itself (its back buttons, and a swipe from the left edge), calling
/// `onExit` on the first screen. Taking it off the screen ends it: an
/// upload in progress stops and its photos are deleted.
public struct VerifNerFlow: View {
    @StateObject private var model: FlowModel
    @Environment(\.colorScheme) private var scheme
    private let options: VerifNerFlowOptions
    private let callbacks: FlowCallbacks

    /// The flow for the session `sessionId` your server opened
    /// (`POST /v1/sessions`), uploading with its `clientToken` (`vn_ct_…`,
    /// never your secret key) to `apiUrl`. The flow reads the session once:
    /// for another session, show a new flow, e.g. with `.id(sessionId)`.
    ///
    /// - `onComplete`: the photos are in. The result is nil in one case: a
    ///   try failed on the network, and the next found the session already
    ///   completed, so the first went through but its answer was lost. Your
    ///   server has the verdict either way (webhook,
    ///   `GET /v1/sessions/:id`); the one here is for display.
    /// - `onError`: an error screen was shown. The flow stays up and offers
    ///   what can be done next.
    /// - `onStep`: each step change, for analytics.
    /// - `onExit`: leave the flow. Shows a close button on the first screen,
    ///   the last screen and errors, and is called by back on the first
    ///   screen.
    public init(
        sessionId: String,
        clientToken: String,
        apiUrl: URL = URL(string: "https://api.verifner.com")!,
        options: VerifNerFlowOptions = VerifNerFlowOptions(),
        onComplete: (@MainActor (VerificationResult?) -> Void)? = nil,
        onError: (@MainActor (VerifNerFlowError) -> Void)? = nil,
        onStep: (@MainActor (FlowStep) -> Void)? = nil,
        onExit: (@MainActor () -> Void)? = nil
    ) {
        self.init(
            model: {
                FlowModel(
                    options: options,
                    client: VerifNerClient(apiUrl: apiUrl, sessionId: sessionId, clientToken: clientToken),
                    ops: NativeImageOps(),
                    links: NativeSystemLinks(),
                    gallery: options.gallery ? GalleryPicker() : nil
                )
            }(),
            options: options,
            callbacks: FlowCallbacks(onComplete: onComplete, onError: onError, onStep: onStep, onExit: onExit)
        )
    }

    /// The flow on `model`, built once (tests pass a model on a fake API).
    init(model: @autoclosure @escaping () -> FlowModel, options: VerifNerFlowOptions, callbacks: FlowCallbacks) {
        _model = StateObject(wrappedValue: model())
        self.options = options
        self.callbacks = callbacks
    }

    public var body: some View {
        // The latest callbacks, so a parent's new closures are the ones
        // called.
        let _ = model.callbacks = callbacks
        let brand = model.brand
        let pal = palette(options.theme, systemDark: scheme == .dark, brand: brand, appearance: options.appearance)
        let scope = FlowScope(
            palette: pal,
            lang: model.lang,
            ops: model.ops,
            links: model.links,
            fontFamily: options.appearance?.fontFamily,
            headingFontFamily: options.appearance?.headingFontFamily,
            showSecured: brand?.showSecured != false,
            showProgress: brand?.showProgress != false,
            branded: brand != nil
        )
        ZStack {
            (model.at.overlay?.isCamera == true ? RGBA(rgb: 0x070506) : pal.bg).color
                .ignoresSafeArea()
            FlowBody(model: model, options: options)
        }
        .environment(\.flow, scope)
        .simultaneousGesture(edgeSwipe)
        .modifier(GallerySheet(picker: model.gallery))
        .onAppear { model.start() }
        .onDisappear { model.stop() }
        .onChange(of: options.lang) { model.setLang($0) }
    }

    /// A swipe from the left edge is the flow's back.
    private var edgeSwipe: some Gesture {
        DragGesture(minimumDistance: 24, coordinateSpace: .global).onEnded { g in
            guard g.startLocation.x <= edgeWidth,
                  g.translation.width >= edgeTravel,
                  abs(g.translation.height) < g.translation.width,
                  model.handlesBack
            else { return }
            model.back()
        }
    }
}

/// How far from the left edge a back swipe starts, in points.
let edgeWidth: CGFloat = 24

/// How far a back swipe travels, in points.
let edgeTravel: CGFloat = 80

/// The flow for apps built with UIKit: ``VerifNerFlow`` in a view controller
/// that presents itself full screen and cannot be swiped down. Present it,
/// and dismiss it from `onExit` and, once the photos are in, `onComplete`.
public final class VerifNerViewController: UIViewController {
    private let host: UIHostingController<VerifNerFlow>

    /// The flow for the session `sessionId`, as ``VerifNerFlow``.
    public init(
        sessionId: String,
        clientToken: String,
        apiUrl: URL = URL(string: "https://api.verifner.com")!,
        options: VerifNerFlowOptions = VerifNerFlowOptions(),
        onComplete: (@MainActor (VerificationResult?) -> Void)? = nil,
        onError: (@MainActor (VerifNerFlowError) -> Void)? = nil,
        onStep: (@MainActor (FlowStep) -> Void)? = nil,
        onExit: (@MainActor () -> Void)? = nil
    ) {
        host = UIHostingController(rootView: VerifNerFlow(
            sessionId: sessionId,
            clientToken: clientToken,
            apiUrl: apiUrl,
            options: options,
            onComplete: onComplete,
            onError: onError,
            onStep: onStep,
            onExit: onExit
        ))
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        isModalInPresentation = true
    }

    /// Not available: build it in code.
    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) is not available")
    }

    override public func viewDidLoad() {
        super.viewDidLoad()
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }
}

// MARK: - Where the flow is

/// A page of the flow, under any overlay.
enum FlowPage: Sendable, Equatable {
    /// The welcome screen.
    case welcome
    /// The document picker.
    case document
    /// The country picker.
    case country
    /// The tips before the document photos.
    case prepare
    /// « Turn the card over ».
    case flip
    /// The chip reading.
    case chip
    /// The tips before the selfie.
    case selfiePrep
}

/// What shows over the page.
enum FlowOverlay: Equatable {
    /// The camera; `opening` counts the openings, so each is a new screen.
    case camera(Kind, opening: Int)
    /// The photo just taken or picked.
    case review(Kind, ImageFile)
    /// A picked photo being cut and scaled.
    case processing
    /// The photos on their way.
    case sending
    /// The end; nil when the answer was lost but the photos went through.
    case result(VerificationResult?)
    /// An error.
    case error(Failure)

    var isCamera: Bool {
        if case .camera = self { return true }
        return false
    }
}

/// Where the flow is.
struct FlowAt: Equatable {
    /// The page.
    var page: FlowPage
    /// What shows over it.
    var overlay: FlowOverlay?
}

/// The step `onStep` reports for `at`.
func flowStep(_ at: FlowAt) -> FlowStep {
    switch at.overlay {
    case let .camera(kind, _):
        switch kind {
        case .front: .front
        case .back: .back
        case .selfie: .selfie
        }
    case .review, .processing: .review
    case .sending: .uploading
    case .result: .result
    case .error: .error
    case nil:
        switch at.page {
        case .welcome: .intro
        case .document, .country: .document
        case .chip: .chip
        case .prepare, .flip, .selfiePrep: .prepare
        }
    }
}

/// The app's callbacks.
struct FlowCallbacks {
    var onComplete: (@MainActor (VerificationResult?) -> Void)?
    var onError: (@MainActor (VerifNerFlowError) -> Void)?
    var onStep: (@MainActor (FlowStep) -> Void)?
    var onExit: (@MainActor () -> Void)?
}

/// The phone has no reader the SDK can use: no `chipReader` was given.
private struct NoChipReader: ChipReading {
    var availability: NfcState { .unavailable }

    func read(
        _ key: MrzKey,
        readPortrait: Bool,
        onProgress: (@Sendable (ChipReadProgress) -> Void)?
    ) async throws -> ChipData {
        throw ChipReadError(.unavailable, "No chip reader was given to the flow")
    }
}

// MARK: - The state machine

/// The flow without its views: where it is, the photos it keeps, the
/// session check, the upload. The view calls its methods as the screens'
/// callbacks; tests call them as the person would.
@MainActor
final class FlowModel: ObservableObject {
    let options: VerifNerFlowOptions
    let client: VerifNerClient
    let ops: any ImageOps
    let links: any SystemLinks
    let reader: any ChipReading
    /// The system's photo picker, when the gallery is offered.
    let gallery: GalleryPicker?
    /// A photo from the gallery, a copy the flow owns; nil when the person
    /// cancels. Nil when the gallery is not offered.
    let pickImage: (@MainActor () async -> ImageFile?)?
    /// The app's callbacks, the latest the view was given.
    var callbacks = FlowCallbacks()

    /// Where the flow is. Each change is reported to `onStep`.
    @Published private(set) var at = FlowAt(page: .welcome, overlay: nil) {
        didSet { report() }
    }
    /// The language shown.
    @Published private(set) var lang: Lang
    /// The console's branding (Entreprise), once the session is read.
    @Published private(set) var brand: Branding?
    /// The session's mode, once known.
    @Published private(set) var mode: SessionMode?
    /// The organisation lets VerifNer keep photos to improve its models.
    @Published private(set) var training = false
    /// The issuing country, alpha-3.
    @Published private(set) var country: String
    /// The document.
    @Published private(set) var doc: DocumentType
    /// The share of the upload sent, 0 to 1.
    @Published private(set) var progress: Double = 0
    /// Waiting before another try of the upload, and why.
    @Published private(set) var retrying: RetryReason?
    /// The pages to go back to.
    @Published private(set) var history: [FlowPage] = []

    /// The countries offered, alpha-3.
    let countries: [String]
    /// What the phone said about NFC; nil when the chip is off.
    let nfcState: NfcState?
    /// The photos confirmed, to upload.
    private(set) var shots: [Kind: ImageFile] = [:]
    /// The chip read, to upload.
    private(set) var chip: ChipData?
    /// The burst of the selfie under review.
    private(set) var burstReview: LivenessBurst?
    /// The burst of the selfie confirmed.
    private(set) var burstKept: LivenessBurst?

    private let scratch: Scratch
    private var started = false
    private var alive = true
    private var upload: Task<Void, Never>?
    private var preflightTask: Task<Void, Never>?
    private var lastKind: Kind = .front
    private var slowLink = false
    private var reported: FlowStep?
    private var openings = 0

    init(
        options: VerifNerFlowOptions,
        client: VerifNerClient,
        ops: any ImageOps,
        links: any SystemLinks,
        gallery: GalleryPicker? = nil,
        pickImage: (@MainActor () async -> ImageFile?)? = nil
    ) {
        self.options = options
        self.client = client
        self.ops = ops
        self.links = links
        reader = options.chipReader ?? NoChipReader()
        self.gallery = gallery
        if let pickImage {
            self.pickImage = pickImage
        } else if let gallery {
            self.pickImage = { @MainActor in await gallery.pick() }
        } else {
            self.pickImage = nil
        }
        lang = options.lang
        let countries = allowedCountries(options.countries, cardOnly: options.documentType == .cni)
        self.countries = countries
        let asked = countryOf(options.country)?.code
        let first = asked.flatMap { countries.contains($0) ? $0 : nil }
            ?? (countries.contains("NER") ? "NER" : countries[0])
        country = first
        let offered = documentsOffered(first, only: options.documentType)
        let want = options.documentType ?? .cni
        doc = offered.contains(want) ? want : (offered.first ?? .passport)
        nfcState = options.nfc == .off ? nil : (options.chipReader?.availability ?? .unavailable)
        scratch = Scratch { [ops] path in
            Task { await ops.discard(URL(fileURLWithPath: path)) }
        }
    }

    // MARK: Path

    /// The chip step is on the path.
    var chipReady: Bool { wantsChipStep(options.nfc, nfcState) }

    private var path: PathOptions {
        PathOptions(
            showWelcome: brand?.showWelcome != false,
            documentType: options.documentType,
            doc: doc,
            selfie: options.selfie,
            chip: chipReady
        )
    }

    /// The progress when `key` shows, 0 to 100.
    func share(_ key: ScreenKey) -> Int { progressShare(path, key) }

    /// The page after the welcome.
    var firstPage: FlowPage {
        firstScreen(options.documentType) == .prepare ? .prepare : .document
    }

    /// The documents offered for the country, in order.
    var docs: [DocumentType] { documentsOffered(country, only: options.documentType) }

    /// The photo that shows the MRZ: the passport's page, a card's back.
    var mrzPhoto: ImageFile? { shots[.back] ?? shots[.front] }

    /// The gallery is offered.
    var offersGallery: Bool { pickImage != nil }

    // MARK: Life

    /// The flow shows: what an earlier run left is deleted, the first step
    /// reported and the session checked. Once.
    func start() {
        guard !started else { return }
        started = true
        if let native = ops as? NativeImageOps {
            Task { await native.clear() }
        }
        report()
        preflight()
    }

    /// The flow went away: the upload stops, the photos are deleted.
    func stop() {
        alive = false
        upload?.cancel()
        preflightTask?.cancel()
        scratch.clear()
    }

    /// The app's language.
    func setLang(_ l: Lang) {
        lang = l
    }

    /// The welcome's switch between French and English.
    func toggleLang() {
        lang = lang == .fr ? .en : .fr
    }

    // MARK: Navigation

    /// Goes to `next`, remembering the page to come back to.
    func show(_ next: FlowPage, remember: Bool = true) {
        if remember { history.append(at.page) }
        at = FlowAt(page: next, overlay: nil)
    }

    /// Back one page; false when there is none.
    @discardableResult
    func goBack() -> Bool {
        guard let previous = history.popLast() else { return false }
        at = FlowAt(page: previous, overlay: nil)
        return true
    }

    /// The page shown is the first and the app can take the person back:
    /// it shows a close button where later pages have back.
    var exitsFromHere: Bool {
        at.overlay == nil && history.isEmpty && callbacks.onExit != nil
    }

    /// The flow handles back: else the app's own back applies.
    var handlesBack: Bool {
        at.overlay != nil || !history.isEmpty || callbacks.onExit != nil
    }

    /// The person went back (the edge swipe): the camera or the review
    /// closes, the page before shows, or, on the first page, the last screen
    /// and errors, the flow is left. Nothing while sending.
    func back() {
        if let o = at.overlay {
            switch o {
            case .camera:
                at.overlay = nil
            case let .review(_, image):
                scratch.drop(image.url.path)
                at.overlay = nil
            case .sending, .processing:
                return
            case .result, .error:
                callbacks.onExit?()
            }
            return
        }
        if goBack() { return }
        callbacks.onExit?()
    }

    private func fail(_ f: Failure) {
        guard alive else { return }
        at.overlay = .error(f)
        callbacks.onError?(VerifNerFlowError(code: f.code, message: f.text.of(lang)))
    }

    // MARK: The session check

    private func preflight() {
        preflightTask?.cancel()
        preflightTask = Task { [weak self] in await self?.checkSession() }
    }

    private func checkSession() async {
        do {
            let s = try await client.session()
            guard alive else { return }
            mode = s.mode
            training = s.training
            if let b = s.branding {
                brand = b
                if b.showWelcome == false && at.page == .welcome {
                    at.page = firstPage
                }
            }
            if s.status != .pending {
                fail(failureFor("session_\(s.status.rawValue)"))
            }
        } catch let e as VerifNerError {
            guard alive else { return }
            switch e {
            case .network:
                let f = failureFor("network")
                fail(Failure(code: f.code, title: f.title, text: f.text, retry: .session))
            case let .api(code, _, _):
                fail(failureFor(code.hasPrefix("session_") || code == "insecure_api_url" ? code : "session_invalid"))
            case .aborted:
                return
            }
        } catch {
            fail(failureFor("session_invalid"))
        }
    }

    // MARK: Steps reported to the app

    private func report() {
        guard started, alive else { return }
        let s = flowStep(at)
        if s != reported {
            reported = s
            callbacks.onStep?(s)
        }
    }

    // MARK: Document and country

    /// A document was tapped.
    func pickDocument(_ d: DocumentType) {
        doc = d
    }

    /// A country was picked: the document stays if the country offers it,
    /// else its first; back to the document page.
    func pickCountry(_ code: String) {
        country = code
        let offered = documentsOffered(code, only: options.documentType)
        if !offered.contains(doc) { doc = offered.first ?? .passport }
        goBack()
    }

    // MARK: Camera, gallery, review

    /// Opens the camera on `kind`, a new one each time.
    func openCamera(_ kind: Kind) {
        lastKind = kind
        openings += 1
        at.overlay = .camera(kind, opening: openings)
    }

    /// The camera's back button.
    func closeCamera() {
        at.overlay = nil
    }

    /// The camera took `image` (the flow owns the file), with the
    /// head-turn burst after a selfie.
    func captured(_ kind: Kind, _ image: ImageFile, _ burst: LivenessBurst?) {
        scratch.keep(image.url.path)
        if kind == .selfie { burstReview = burst }
        at.overlay = .review(kind, image)
    }

    /// The camera could not open or take the photo.
    func cameraFailed(_ code: String) {
        fail(failureFor(code))
    }

    /// A photo from the gallery for `kind` (never the selfie).
    func fromGallery(_ kind: Kind) async {
        guard let pick = pickImage, kind != .selfie else { return }
        lastKind = kind
        guard let picked = await pick() else { return }
        guard alive else {
            await ops.discard(picked.url)
            return
        }
        at.overlay = .processing
        do {
            // The picked file is the flow's own copy: it goes once cut.
            let image = try await prepareUpload(picked, ops, ownSource: true)
            if alive {
                scratch.keep(image.url.path)
                at.overlay = .review(kind, image)
            } else {
                await ops.discard(image.url)
            }
        } catch {
            fail(failureFor("file_unreadable"))
        }
    }

    // The photo check. Advice only. It gets a lighter copy, and once one
    // check has timed out the link is known to be slow: the next ones are
    // skipped rather than slow down the upload that matters.

    /// What the photo check says about `image`, or nil.
    func checkPhoto(_ image: ImageFile, _ side: Side) async -> PrecheckAnswer? {
        if slowLink { return nil }
        let copy = await precheckCopy(image, ops)
        let answer = await client.precheck(copy ?? image, document: doc, side: side) { [weak self] in
            Task { @MainActor in self?.slowLink = true }
        }
        if let copy { await ops.discard(copy.url) }
        return answer
    }

    /// « Reprendre » on the review.
    func retake(_ kind: Kind, _ image: ImageFile) {
        scratch.drop(image.url.path)
        if kind == .selfie { burstReview = nil }
        openCamera(kind)
    }

    /// « Confirmer » on the review: the photo is kept and the flow goes on.
    func confirm(_ kind: Kind, _ image: ImageFile) {
        if let old = shots[kind], old.url != image.url { scratch.drop(old.url.path) }
        shots[kind] = image
        if kind == .selfie { burstKept = burstReview }
        switch nextAfter(kind, doc, selfie: options.selfie, chip: chipReady) {
        case .send: send()
        case .flip: show(.flip)
        case .chip: show(.chip)
        case .selfiePrep: show(.selfiePrep)
        }
    }

    /// The chip step is over, with a chip or without.
    func leaveChip(_ read: ChipData?) {
        chip = read
        if afterChip(selfie: options.selfie) == .send {
            send()
        } else {
            show(.selfiePrep)
        }
    }

    // MARK: Sending

    private func dropShots() {
        for f in shots.values {
            scratch.drop(f.url.path)
        }
        shots.removeAll()
        burstReview = nil
        burstKept = nil
    }

    /// Sends the photos kept. A double tap, or Retry while a send is on its
    /// way, starts nothing more.
    func send() {
        guard upload == nil else { return }
        history.removeAll()
        progress = 0
        retrying = nil
        at.overlay = .sending
        guard let front = shots[.front] else {
            fail(failureFor("unreadable"))
            return
        }
        let face = shots[.selfie]
        let files = UploadFiles(
            front: front,
            back: shots[.back],
            selfie: face,
            chip: chip,
            liveness: face != nil ? burstKept : nil
        )
        upload = Task { [weak self] in await self?.uploading(files) }
    }

    private func uploading(_ files: UploadFiles) async {
        defer { upload = nil }
        let how = UploadOptions(
            onProgress: { [weak self] f in Task { @MainActor in self?.sent(f) } },
            onRetry: { [weak self] _, reason in Task { @MainActor in self?.waiting(reason) } }
        )
        do {
            let out = try await client.verify(files, options: how)
            guard alive else { return }
            switch out {
            case let .sent(result):
                dropShots()
                at.overlay = .result(result)
                callbacks.onComplete?(result)
            case let .failed(_, error):
                let f = failureFor(error.code)
                // Photos that can no longer be sent go now; a retake replaces
                // them anyway.
                if f.retry != .send { dropShots() }
                fail(f)
            }
        } catch {
            // Nil: cancelled, the flow went away.
            guard alive, let f = failureFor(error) else { return }
            fail(f)
        }
    }

    private func sent(_ f: Double) {
        guard alive else { return }
        progress = f
        if f >= 1 { retrying = nil }
    }

    private func waiting(_ reason: RetryReason) {
        guard alive else { return }
        retrying = reason
    }

    /// The error screen's retry button: what `f.retry` says.
    func retry(_ f: Failure) {
        switch f.retry {
        case .retake:
            dropShots()
            chip = nil
            history.removeAll()
            show(.prepare, remember: false)
        case .camera:
            openCamera(lastKind)
        case .send:
            send()
        case .page:
            at.overlay = nil
        case .session:
            at.overlay = nil
            preflight()
        case nil:
            break
        }
    }
}

// MARK: - The view

/// The screen for where the model is.
private struct FlowBody: View {
    @ObservedObject var model: FlowModel
    let options: VerifNerFlowOptions

    private var flags: String? { options.flagsUrl?.absoluteString }

    private var back: (() -> Void)? {
        model.history.isEmpty ? nil : { [model] in model.goBack() }
    }

    private var close: (() -> Void)? {
        guard model.callbacks.onExit != nil else { return nil }
        return { [model] in model.callbacks.onExit?() }
    }

    private func gallery(_ kind: Kind) -> (() -> Void)? {
        guard model.offersGallery, kind != .selfie else { return nil }
        return { [model] in Task { await model.fromGallery(kind) } }
    }

    var body: some View {
        switch model.at.overlay {
        case let .camera(kind, opening):
            CameraScreen(
                kind: kind,
                doc: kind == .back ? .cni : model.doc,
                autoCapture: options.autoCapture,
                liveness: options.liveness && kind == .selfie,
                faceModel: options.faceModel,
                onGallery: gallery(kind),
                onBack: { [model] in model.closeCamera() },
                onCaptured: { [model] in model.captured(kind, $0, $1) },
                onError: { [model] in model.cameraFailed($0) }
            )
            .id(opening)
        case let .review(kind, image):
            review(kind, image)
                .id(image.url)
        case .processing:
            Processing(share: model.share(.front))
        case .sending:
            Sending(progress: model.progress, retrying: model.retrying)
        case let .result(result):
            ResultScreen(
                result: result,
                showVerdict: options.showVerdict,
                appName: model.brand?.appName,
                onClose: close
            )
        case let .error(failure):
            ErrorScreen(
                failure: failure,
                onRetry: { [model] in model.retry(failure) },
                onSettings: offersSettings(failure) ? { [model] in Task { _ = await model.links.openAppSettings() } } : nil,
                onClose: close
            )
        case nil:
            page.environment(\.flowExit, model.exitsFromHere ? FlowExit { [model] in model.callbacks.onExit?() } : nil)
        }
    }

    private func review(_ kind: Kind, _ image: ImageFile) -> Review {
        let key: ScreenKey
        let side: Side?
        switch kind {
        case .front: (key, side) = (.front, .front)
        case .back: (key, side) = (.back, .back)
        case .selfie: (key, side) = (.selfie, nil)
        }
        let check: (@MainActor () async -> PrecheckAnswer?)?
        if options.precheck, let side {
            check = { [model] in await model.checkPhoto(image, side) }
        } else {
            check = nil
        }
        return Review(
            share: model.share(key),
            side: side,
            image: image,
            moved: kind == .selfie && model.burstReview != nil,
            precheck: check,
            onRetake: { [model] in model.retake(kind, image) },
            onConfirm: { [model] in model.confirm(kind, image) }
        )
    }

    @ViewBuilder
    private var page: some View {
        switch model.at.page {
        case .welcome:
            Welcome(
                mode: model.mode,
                training: model.training,
                brand: model.brand,
                selfie: options.selfie,
                onLang: { [model] in model.toggleLang() },
                onStart: { [model] in model.show(model.firstPage) }
            )
        case .document:
            ChooseDocument(
                share: model.share(.document),
                onBack: back,
                doc: model.doc,
                docs: model.docs,
                country: model.country,
                flags: flags,
                onCountry: model.countries.count > 1 ? { [model] in model.show(.country) } : nil,
                passportOnly: showsPassportOnly(model.country, documentType: options.documentType),
                training: model.training,
                onPick: { [model] in model.pickDocument($0) },
                onContinue: { [model] in model.show(.prepare) }
            )
        case .country:
            CountryPicker(
                share: model.share(.document),
                onBack: back,
                countries: model.countries,
                current: model.country,
                flags: flags,
                onPick: { [model] in model.pickCountry($0) }
            )
        case .prepare:
            Prepare(
                share: model.share(.prepare),
                onBack: back,
                doc: model.doc,
                country: options.documentType == .passport ? nil : model.country,
                flags: flags,
                onShoot: { [model] in model.openCamera(.front) },
                onUpload: gallery(.front)
            )
        case .chip:
            ChipStep(
                share: Double(model.share(.chip)),
                photo: model.mrzPhoto,
                passport: model.doc == .passport,
                required: options.nfc == .required,
                reader: model.reader,
                findKey: { [client = model.client] in await client.mrzKey($0) },
                onDone: { [model] in model.leaveChip($0) },
                onSkip: { [model] in model.leaveChip(nil) },
                onBack: back,
                onExit: close
            )
        case .flip:
            Flip(
                share: model.share(.flip),
                onBack: back,
                onShoot: { [model] in model.openCamera(.back) },
                onUpload: gallery(.back)
            )
        case .selfiePrep:
            SelfieTips(
                share: model.share(.selfiePrep),
                onBack: back,
                training: model.training,
                onShoot: { [model] in model.openCamera(.selfie) }
            )
        }
    }
}

// MARK: - The gallery

/// The system's photo picker, awaited: `pick()` shows it and returns the
/// photo chosen, copied into the SDK's folder, or nil.
@MainActor
final class GalleryPicker: ObservableObject {
    /// The picker shows.
    @Published var open = false
    private var waiting: CheckedContinuation<ImageFile?, Never>?
    private var loading = false

    /// Shows the picker; the photo chosen, or nil when the person cancels or
    /// it cannot be read.
    func pick() async -> ImageFile? {
        finish(nil)
        return await withCheckedContinuation { c in
            waiting = c
            open = true
        }
    }

    /// The picker answered: a photo, or nothing.
    func picked(_ provider: NSItemProvider?) {
        guard let provider else {
            finish(nil)
            return
        }
        loading = true
        open = false
        let copy = Self.copy(provider)
        Task {
            let file = await copy()
            loading = false
            finish(file)
        }
    }

    /// The sheet went, swiped down or after a choice.
    func dismissed() {
        if !loading { finish(nil) }
    }

    private func finish(_ file: ImageFile?) {
        open = false
        let c = waiting
        waiting = nil
        c?.resume(returning: file)
    }

    /// Copies the picked photo into the SDK's folder: the picker's own file
    /// goes once its callback returns.
    private nonisolated static func copy(_ provider: NSItemProvider) -> @Sendable () async -> ImageFile? {
        let type = UTType.image.identifier
        guard provider.hasItemConformingToTypeIdentifier(type) else { return { nil } }
        // `@unchecked`: the provider is used once, from this closure only.
        let box = ProviderBox(provider)
        return {
            await withCheckedContinuation { (c: CheckedContinuation<ImageFile?, Never>) in
                box.provider.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
                    guard let url else {
                        c.resume(returning: nil)
                        return
                    }
                    let ext = url.pathExtension.isEmpty ? "jpg" : url.pathExtension
                    let dest = NativeImage.outputDir().appendingPathComponent("pick-\(UUID().uuidString).\(ext)")
                    do {
                        try FileManager.default.copyItem(at: url, to: dest)
                        c.resume(returning: ImageFile(url: dest))
                    } catch {
                        c.resume(returning: nil)
                    }
                }
            }
        }
    }
}

// `@unchecked`: NSItemProvider is not marked Sendable; the box hands it to
// one closure that calls it once, never at the same time as anything else.
private final class ProviderBox: @unchecked Sendable {
    let provider: NSItemProvider

    init(_ provider: NSItemProvider) {
        self.provider = provider
    }
}

/// The picker as a sheet, when the gallery is offered.
private struct GallerySheet: ViewModifier {
    let picker: GalleryPicker?

    func body(content: Content) -> some View {
        if let picker {
            content.modifier(Shown(picker: picker))
        } else {
            content
        }
    }

    private struct Shown: ViewModifier {
        @ObservedObject var picker: GalleryPicker

        func body(content: Content) -> some View {
            content.sheet(isPresented: $picker.open, onDismiss: { picker.dismissed() }) {
                PhotoPicker { picker.picked($0) }
                    .ignoresSafeArea()
            }
        }
    }
}

/// `PHPickerViewController`: one image, no photo library permission.
private struct PhotoPicker: UIViewControllerRepresentable {
    let onPick: @MainActor (NSItemProvider?) -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: PHPickerViewController, context: Context) {
        context.coordinator.onPick = onPick
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    @MainActor
    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        var onPick: @MainActor (NSItemProvider?) -> Void

        init(onPick: @escaping @MainActor (NSItemProvider?) -> Void) {
            self.onPick = onPick
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            onPick(results.first?.itemProvider)
        }
    }
}
