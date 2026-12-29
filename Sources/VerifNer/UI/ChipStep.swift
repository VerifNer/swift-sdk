import Combine
import SwiftUI
import UIKit

// Kept identical to the Flutter SDK (lib/src/ui/chip_step.dart) and the
// React Native SDK (src/ui/ChipStep.tsx); the helpers `chipProgress` and
// `chipFailure` are in Core/ChipReading.swift.
//
// The chip step: check that the phone can read, find the key that opens
// the chip (read from the photo by the API, else typed), then read the chip
// while the person holds the phone on the document. With the optional
// policy the person can always go on without it; with required there is no
// way round, and a phone without a reader says so. The reader is any
// `ChipReading`: `NFCChipReader` from the `VerifNerNFC` product, which this
// target never imports. iOS shows its own sheet, with its own Cancel, so
// there is no cancel button here, and iOS has no NFC switch: the "turn NFC
// on" screen only shows for a reader that says `.disabled`.

/// Which screen of the chip step shows.
enum ChipPhase: Sendable, Equatable {
    /// Asking the phone.
    case checking
    /// NFC is off: a way to the settings.
    case enable
    /// Required, and this phone cannot read: the dead end.
    case blocked
    /// Asking the API for the key in the photo.
    case finding
    /// The key, typed by the person.
    case form
    /// Ready to read.
    case ready
    /// Reading.
    case reading
}

/// What the step does next, beyond showing its new phase.
enum ChipNext: Sendable, Equatable {
    /// Nothing more.
    case stay
    /// Ask the API for the key in the photo.
    case findKey
    /// Go on without the chip.
    case skip
}

/// The chip step's decisions, without the view: where it is, the key, the
/// note under the button and the failures so far.
struct ChipStepState: Sendable, Equatable {
    /// No way round the chip.
    let required: Bool
    /// The screen shown.
    var phase = ChipPhase.checking
    /// The key the chip is opened with.
    var key: MrzKey?
    /// The note under the button, or over the form.
    var note: Copy?
    /// How far the reading is.
    var progress: ChipReadProgress?
    /// Failed readings, the closed ones not counted.
    var fails = 0
    private var keyAsked = false

    init(required: Bool) {
        self.required = required
    }

    /// The person may go on without the chip.
    var optional: Bool { !required }

    /// Enough failures: going on without the chip is offered first.
    var giveUp: Bool { optional && fails >= chipTries }

    /// The reading button's label.
    var startLabel: Copy { note != nil ? .retry : .chipStart }

    /// Reading, and the document not found yet.
    var waiting: Bool {
        phase == .reading && (progress?.step ?? .waiting) == .waiting
    }

    /// What the phone said.
    mutating func checked(_ state: NfcState) -> ChipNext {
        switch chipEntry(required ? .required : .optional, state) {
        case .skip:
            return .skip
        case .blocked:
            phase = .blocked
            return .stay
        case .enable:
            phase = .enable
            return .stay
        case .read:
            if keyAsked { return .stay }
            keyAsked = true
            phase = .finding
            return .findKey
        }
    }

    /// The key the API found in the photo, or nil: the form.
    mutating func found(_ key: MrzKey?) {
        if let key {
            self.key = key
            phase = .ready
        } else {
            phase = .form
        }
    }

    /// A reading starts; the key to read with, or nil when there is none
    /// or one is already under way.
    mutating func startReading() -> MrzKey? {
        guard let key, phase != .reading else { return nil }
        note = nil
        progress = ChipReadProgress(.waiting, 0)
        phase = .reading
        return key
    }

    /// The reader's progress.
    mutating func progressed(_ p: ChipReadProgress) {
        if phase == .reading { progress = p }
    }

    /// A reading stopped with `code`.
    mutating func failed(_ code: ChipReadError.Code) -> ChipNext {
        if code == .unavailable {
            if optional { return .skip }
            phase = .blocked
            return .stay
        }
        let f = chipFailure(code)
        let n = code == .cancelled ? fails : fails + 1
        fails = n
        note = n >= chipTries && !f.askKey
            ? (optional ? .chipGiveUp : .chipGiveUpRequired)
            : f.text
        phase = f.askKey ? .form : .ready
        return .stay
    }

    /// The typed key; false, with a note, when it is not in MRZ form.
    mutating func submit(number: String, birth: String, expiry: String) -> Bool {
        do {
            key = try MrzKey(
                documentNumber: number.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
                dateOfBirth: birth.trimmingCharacters(in: .whitespacesAndNewlines),
                dateOfExpiry: expiry.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            note = nil
            phase = .ready
            return true
        } catch {
            note = .chipKeyBad
            return false
        }
    }
}

/// Runs the chip step against a reader; the view draws what it publishes.
@MainActor
final class ChipStepModel: ObservableObject {
    /// Where the step is.
    @Published private(set) var state: ChipStepState
    /// The form's fields, filled with the key the API found.
    @Published var number = ""
    /// YYMMDD.
    @Published var birth = ""
    /// YYMMDD.
    @Published var expiry = ""

    private let reader: any ChipReading
    private let photo: ImageFile?
    private let findKey: @MainActor (ImageFile) async -> MrzKey?
    /// Read.
    var onDone: (ChipData) -> Void = { _ in }
    /// Go on without the chip.
    var onSkip: () -> Void = {}

    private var started = false
    private var done = false
    private var reading: Task<Void, Never>?

    init(
        required: Bool,
        photo: ImageFile?,
        reader: any ChipReading,
        findKey: @escaping @MainActor (ImageFile) async -> MrzKey?
    ) {
        state = ChipStepState(required: required)
        self.photo = photo
        self.reader = reader
        self.findKey = findKey
    }

    /// The step is shown: ask the phone. Once.
    func appear() {
        guard !started else { return }
        started = true
        check()
    }

    /// The step went away: a reading under way is cancelled.
    func disappear() {
        done = true
        reading?.cancel()
    }

    /// Back from the settings: NFC may be on now.
    func resumed() {
        if state.phase == .enable { check() }
    }

    /// Asks the phone, then goes where it says.
    func check() {
        guard !done else { return }
        switch state.checked(reader.availability) {
        case .skip:
            onSkip()
        case .findKey:
            Task { await askKey() }
        case .stay:
            break
        }
    }

    private func askKey() async {
        var found: MrzKey?
        if let photo { found = await findKey(photo) }
        guard !done else { return }
        state.found(found)
        if let found {
            number = found.documentNumber
            birth = found.dateOfBirth
            expiry = found.dateOfExpiry
        }
    }

    /// Reads the chip with the key.
    func read() {
        guard !done, let key = state.startReading() else { return }
        let reader = reader
        reading = Task {
            do {
                let chip = try await reader.read(key) { p in
                    Task { @MainActor [weak self] in self?.state.progressed(p) }
                }
                if !done { onDone(chip) }
            } catch {
                guard !done else { return }
                let code = (error as? ChipReadError)?.code ?? (Task.isCancelled ? .cancelled : .failed)
                if state.failed(code) == .skip { onSkip() }
            }
        }
    }

    /// The form's key.
    func submit() {
        _ = state.submit(number: number, birth: birth, expiry: expiry)
    }

    /// Android's NFC settings, else the app's own page.
    func openSettings(_ links: (any SystemLinks)?) {
        guard let links else { return }
        Task {
            if await links.openNfcSettings() { return }
            _ = await links.openAppSettings()
        }
    }
}

/// The chip step.
///
/// Inputs: `share` (progress, 0 to 100), `photo` (the shot that shows the
/// MRZ: the passport page, a card's back), `passport` (where the chip is:
/// the cover, else the card's centre), `required` (no way round it; the
/// optional policy otherwise), `reader` (the NFC reader; a fake in tests).
///
/// Callbacks:
/// - `findKey(photo)`: the key read by the API (`VerifNerClient.mrzKey`), or
///   nil: the person types it.
/// - `onDone(chip)`: read; the chip's files for the upload.
/// - `onSkip()`: go on without the chip; called by itself, without a
///   screen, when the policy is optional and the phone has no reader.
/// - `onBack`: the back button; hidden while reading.
/// - `onExit`: leave the flow, from the dead end of a required chip on a
///   phone without a reader.
struct ChipStep: View {
    /// Progress, 0 to 100.
    let share: Double
    /// Where the chip is: a passport's cover, else a card's centre.
    let passport: Bool
    /// The back button.
    var onBack: (() -> Void)?
    /// Read.
    let onDone: (ChipData) -> Void
    /// Go on without the chip.
    let onSkip: () -> Void
    /// Leave the flow.
    var onExit: (() -> Void)?

    @StateObject private var model: ChipStepModel
    @Environment(\.flow) private var flow

    init(
        share: Double,
        photo: ImageFile?,
        passport: Bool,
        required: Bool,
        reader: any ChipReading,
        findKey: @escaping @MainActor (ImageFile) async -> MrzKey?,
        onDone: @escaping (ChipData) -> Void,
        onSkip: @escaping () -> Void,
        onBack: (() -> Void)? = nil,
        onExit: (() -> Void)? = nil
    ) {
        self.share = share
        self.passport = passport
        self.onBack = onBack
        self.onDone = onDone
        self.onSkip = onSkip
        self.onExit = onExit
        _model = StateObject(wrappedValue: ChipStepModel(
            required: required, photo: photo, reader: reader, findKey: findKey
        ))
    }

    var body: some View {
        let _ = keepCallbacks()
        content
            .onAppear { model.appear() }
            .onDisappear { model.disappear() }
            .onReceive(
                NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
                    .map { _ in () }
                    .receive(on: DispatchQueue.main)
            ) { model.resumed() }
    }

    private func keepCallbacks() {
        model.onDone = onDone
        model.onSkip = onSkip
    }

    private var skip: ActionButton? {
        model.state.optional
            ? ActionButton(label: flow.t(.chipSkip), onTap: onSkip, primary: model.state.giveUp)
            : nil
    }

    @ViewBuilder
    private var noteLine: some View {
        if let note = model.state.note {
            let text = flow.t(note)
            Txt(text, size: 17, weight: .medium, color: flow.palette.bad, height: 25)
                .announcesChanges(text)
                .padding(.top, 10)
        }
    }

    @ViewBuilder
    private var content: some View {
        let p = flow.palette
        let s = model.state
        switch s.phase {
        case .checking, .finding:
            Screen(share: share, onBack: onBack, middle: true) {
                Spinner()
                Txt(flow.t(.chipFinding), size: 17, color: p.mid, align: .center)
                    .padding(.top, 10)
            }
        case .enable:
            Screen(
                share: share, onBack: onBack, title: flow.t(.nfcOffTitle), help: flow.t(.nfcOffHelp), middle: true
            ) {
                Disc(xml: VnIcons.scan, tone: .warn)
            } foot: {
                ActionButton(label: flow.t(.nfcOpenSettings), onTap: { model.openSettings(flow.links) })
                skip
            }
        case .blocked:
            Screen(
                share: share, onBack: onBack, title: flow.t(.nfcBlockedTitle), help: flow.t(.nfcBlockedHelp),
                middle: true
            ) {
                Disc(xml: VnIcons.alert, tone: .bad)
            } foot: {
                if let onExit {
                    ActionButton(label: flow.t(.close), onTap: onExit, primary: false)
                }
            }
        case .form:
            Screen(share: share, onBack: onBack, title: flow.t(.chipKeyTitle), help: flow.t(.chipKeyHelp)) {
                noteLine
                field(.chipNumber, $model.number, digits: false)
                field(.chipBirth, $model.birth, digits: true)
                field(.chipExpiry, $model.expiry, digits: true)
            } foot: {
                ActionButton(label: flow.t(.chipContinue), onTap: { model.submit() })
                skip
            }
        case .ready, .reading:
            let reading = s.phase == .reading
            let done = chipProgress(s.progress)
            Screen(
                share: share, onBack: reading ? nil : onBack, title: flow.t(.chipTitle), help: flow.t(.chipHelp),
                middle: true
            ) {
                Illustration(chipIllustration(ios: true, passport: passport))
                Txt(
                    flow.t(.chipWhereIos) + " " + flow.t(passport ? .chipWherePassport : .chipWhereCard),
                    size: 14, color: p.mid, align: .center
                )
                .padding(.top, 14)
                if reading {
                    Txt(flow.t(s.waiting ? .chipWaiting : .chipReading), size: 17, color: p.mid, align: .center)
                        .padding(.top, 10)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Rounded(radius: 3).fill(p.border.color)
                            Rounded(radius: 3).fill(p.acc.color).frame(width: geo.size.width * CGFloat(done))
                        }
                    }
                    .frame(height: 6)
                    .padding(.top, 20)
                    .accessibilityElement()
                    .accessibilityValue("\(Int((done * 100).rounded())) %")
                } else {
                    noteLine
                }
            } foot: {
                // iOS shows its own sheet, with its own Cancel.
                if !reading {
                    if s.giveUp { skip }
                    ActionButton(
                        label: flow.t(s.startLabel), onTap: { model.read() }, primary: !s.giveUp, icon: VnIcons.scan
                    )
                    if !s.giveUp { skip }
                }
            }
        }
    }

    private func field(_ label: Copy, _ text: Binding<String>, digits: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Txt(flow.t(label), size: 14, color: flow.palette.mid)
            Field(
                text: text, label: flow.t(label), digits: digits, capitals: !digits,
                maxLength: digits ? 6 : 24, size: 18, letterSpacing: 1
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 18)
    }
}
