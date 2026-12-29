// Kept identical to @verifner/web, the React Native SDK (src/core/flow.ts)
// and the Flutter SDK (lib/src/core/flow.dart).
//
// The order of the screens, kept apart from the UI so it can be tested: the
// same path everywhere (welcome, document, prepare, front, flip + back for a
// card, chip, selfie tips + selfie, sending).

/// What is photographed.
enum Kind: Sendable, Equatable {
    /// The side with the portrait, or a passport's data page.
    case front
    /// A card's other side.
    case back
    /// The person's face.
    case selfie
}

/// Steps reported to `onStep`, the same names as the other SDKs.
public enum FlowStep: String, Sendable, Equatable, CaseIterable {
    /// The welcome screen.
    case intro
    /// The document picker.
    case document
    /// The tips before the document photos.
    case prepare
    /// The front photo.
    case front
    /// The back photo.
    case back
    /// The chip reading.
    case chip
    /// The selfie.
    case selfie
    /// Checking a photo before going on.
    case review
    /// Sending the photos.
    case uploading
    /// The last screen.
    case result
    /// An error screen.
    case error
}

/// The screens, in the order they may come.
enum ScreenKey: Sendable, Equatable {
    /// The welcome screen.
    case welcome
    /// The document picker.
    case document
    /// The tips before the document photos.
    case prepare
    /// The front photo.
    case front
    /// « Turn the card over ».
    case flip
    /// The back photo.
    case back
    /// The chip reading.
    case chip
    /// The tips before the selfie.
    case selfiePrep
    /// The selfie.
    case selfie
    /// Sending the photos.
    case sending
}

/// What decides the path.
struct PathOptions: Sendable, Equatable {
    /// The welcome screen comes first.
    let showWelcome: Bool
    /// The document the session or the options fixed, if any.
    let documentType: DocumentType?
    /// The document the person picked.
    let doc: DocumentType
    /// A selfie is taken.
    let selfie: Bool
    /// The chip is read over NFC after the document photos.
    let chip: Bool

    init(showWelcome: Bool, documentType: DocumentType? = nil, doc: DocumentType, selfie: Bool, chip: Bool = false) {
        self.showWelcome = showWelcome
        self.documentType = documentType
        self.doc = doc
        self.selfie = selfie
        self.chip = chip
    }
}

/// The paper CNI has no chip.
func hasChip(_ doc: DocumentType) -> Bool {
    doc != .cniOld
}

/// The screens, in order.
func flowPath(_ o: PathOptions) -> [ScreenKey] {
    var p: [ScreenKey] = []
    if o.showWelcome { p.append(.welcome) }
    if o.documentType != .passport { p.append(.document) }
    p.append(.prepare)
    p.append(.front)
    if o.doc == .cni { p += [.flip, .back] }
    if o.chip && hasChip(o.doc) { p.append(.chip) }
    if o.selfie { p += [.selfiePrep, .selfie] }
    p.append(.sending)
    return p
}

/// Share of the path done when `key` shows, 0 to 100.
func progressShare(_ o: PathOptions, _ key: ScreenKey) -> Int {
    let p = flowPath(o)
    let i = p.firstIndex(of: key) ?? 0
    return Int((Double(i) / Double(p.count - 1) * 100).rounded())
}

/// The screen after the welcome: the document picker, or the passport tips
/// when a passport is asked for.
func firstScreen(_ documentType: DocumentType?) -> ScreenKey {
    documentType == .passport ? .prepare : .document
}

/// Where a confirmed photo leads.
enum NextAfterPhoto: Sendable, Equatable {
    /// « Turn the card over ».
    case flip
    /// The chip reading.
    case chip
    /// The tips before the selfie.
    case selfiePrep
    /// Sending.
    case send
}

/// Where a confirmed photo of `kind` leads.
func nextAfter(_ kind: Kind, _ doc: DocumentType, selfie: Bool, chip: Bool = false) -> NextAfterPhoto {
    if kind == .front && doc == .cni { return .flip }
    if kind != .selfie && chip && hasChip(doc) { return .chip }
    if kind != .selfie && selfie { return .selfiePrep }
    return .send
}

/// Where the chip step leads, read or skipped.
func afterChip(selfie: Bool) -> NextAfterPhoto {
    selfie ? .selfiePrep : .send
}

// MARK: - NFC

/// Whether the chip is read.
public enum NfcPolicy: String, Sendable, Equatable, CaseIterable {
    /// No chip step.
    case off
    /// The chip is read when the phone can, and the person may go on without
    /// it.
    case optional
    /// No way round it; a phone that cannot read a chip cannot finish.
    case required
}

/// What the phone said.
public enum NfcState: String, Sendable, Equatable, CaseIterable {
    /// NFC is there and on.
    case ready
    /// It is there but turned off (Android).
    case disabled
    /// No reader.
    case unavailable
}

/// Whether the chip step is on the path. A phone known to have no reader
/// skips it, unless the chip is required: then the step says why the
/// verification cannot go on. Before the phone answers (nil), it is kept.
func wantsChipStep(_ policy: NfcPolicy, _ state: NfcState?) -> Bool {
    if policy == .off { return false }
    return policy == .required || state != .unavailable
}

/// The chip step's first screen.
enum ChipEntry: Sendable, Equatable {
    /// Read the chip.
    case read
    /// Ask the person to turn NFC on.
    case enable
    /// The chip is required and the phone cannot read it.
    case blocked
    /// Go on without the chip.
    case skip
}

/// The chip step's first screen, from the policy and the phone.
func chipEntry(_ policy: NfcPolicy, _ state: NfcState) -> ChipEntry {
    if policy == .off { return .skip }
    if state == .ready { return .read }
    if state == .disabled { return .enable }
    return policy == .required ? .blocked : .skip
}

/// Failed readings after which going on without the chip is offered first.
let chipTries = 3
