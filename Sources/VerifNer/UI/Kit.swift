import SwiftUI
import UIKit

// Kept identical to the Flutter SDK (lib/src/ui/kit.dart, and `Consent` of
// lib/src/ui/screens.dart) and the React Native SDK (src/ui/kit.tsx, and
// `Consent` of src/ui/VerifNerFlow.tsx).
//
// The pieces every screen is built from, after the layout of the web SDK: a
// top row (back, progress, language), a title and one sentence of help, the
// content, and a pinned foot with the action and the "Sécurisé par
// VerifNer" line. Measurements are the other SDKs' points; text follows the
// person's text size up to `largestTypeSize`, drawings and boxes do not.
// Names that would hide SwiftUI's are prefixed: `ActionButton` is Flutter's
// `Button`, `SectionLabel` its `Label`.

/// Text in the flow's font, the text colour by default. `header` marks a
/// screen title for VoiceOver and uses the heading font.
struct Txt: View {
    /// What it says.
    let text: String
    /// Font size, in points at the default text size.
    var size: CGFloat = 16
    /// Font weight.
    var weight: Font.Weight = .regular
    /// The text colour by default.
    var color: RGBA?
    /// Alignment of its lines.
    var align: TextAlignment = .leading
    /// Line height, in points at the default text size.
    var height: CGFloat?
    /// Letter spacing.
    var letterSpacing: CGFloat?
    /// One line or more; one line shrinks a little rather than wrap.
    var maxLines: Int?
    /// A screen title.
    var header = false
    /// A link.
    var underline = false

    @Environment(\.flow) private var flow
    @Environment(\.dynamicTypeSize) private var typeSize

    init(
        _ text: String,
        size: CGFloat = 16,
        weight: Font.Weight = .regular,
        color: RGBA? = nil,
        align: TextAlignment = .leading,
        height: CGFloat? = nil,
        letterSpacing: CGFloat? = nil,
        maxLines: Int? = nil,
        header: Bool = false,
        underline: Bool = false
    ) {
        self.text = text
        self.size = size
        self.weight = weight
        self.color = color
        self.align = align
        self.height = height
        self.letterSpacing = letterSpacing
        self.maxLines = maxLines
        self.header = header
        self.underline = underline
    }

    var body: some View {
        let scaled = scaledSize(size, for: typeSize)
        let family = header ? (flow.headingFontFamily ?? flow.fontFamily) : flow.fontFamily
        let font = flowFont(family: family, size: scaled, weight: weight)
        let ink = (color ?? flow.palette.text).color
        Text(text)
            .font(Font(font))
            .kerning(letterSpacing ?? 0)
            .underline(underline, color: ink)
            .foregroundColor(ink)
            .multilineTextAlignment(align)
            .lineSpacing(height.map { max(0, $0 * scaled / size - font.lineHeight) } ?? 0)
            .lineLimit(maxLines)
            .minimumScaleFactor(maxLines == 1 ? 0.85 : 1)
            .fixedSize(horizontal: false, vertical: maxLines == nil)
            .accessibilityAddTraits(header ? .isHeader : [])
    }
}

/// A drawing of the SDK in the theme's colours; `color` is `currentColor`.
struct Ico: View {
    /// The SVG.
    let xml: String
    /// Width of the box.
    var width: CGFloat = 24
    /// Height of the box; `width` when nil.
    var height: CGFloat?
    /// `currentColor`; the text colour when nil.
    var color: RGBA?

    @Environment(\.flow) private var flow

    init(_ xml: String, width: CGFloat = 24, height: CGFloat? = nil, color: RGBA? = nil) {
        self.xml = xml
        self.width = width
        self.height = height
        self.color = color
    }

    var body: some View {
        SvgView(xml: xml, width: width, height: height, color: color ?? flow.palette.text, vars: flow.vars)
    }
}

/// How a `Tap` answers a press, as in the other SDKs: it dims, shrinks or
/// fills while pressed.
private struct TapStyle: ButtonStyle {
    let pressedScale: CGFloat
    let pressedOpacity: Double
    let pressedColor: RGBA?
    let cornerRadius: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                Rounded(radius: cornerRadius)
                    .fill((configuration.isPressed ? pressedColor : nil)?.color ?? Color.clear)
            )
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? pressedScale : 1)
            .opacity(configuration.isPressed ? pressedOpacity : 1)
            .animation(.easeOut(duration: 0.09), value: configuration.isPressed)
    }
}

/// Something to tap, with the feedback the other SDKs give. VoiceOver hears
/// a button (or a link), dimmed when `onTap` is nil.
struct Tap<Content: View>: View {
    /// Nil disables it.
    let onTap: (() -> Void)?
    /// What VoiceOver says, when the content's text is not enough.
    var label: String?
    /// Size while pressed.
    var pressedScale: CGFloat = 1
    /// Opacity while pressed.
    var pressedOpacity: Double = 1
    /// Background while pressed.
    var pressedColor: RGBA?
    /// Corners of `pressedColor`.
    var cornerRadius: CGFloat = 0
    /// A choice in a list, or a radio button's state: VoiceOver says
    /// "selected".
    var selected: Bool?
    /// A link rather than a button.
    var link = false
    /// What is drawn.
    let content: Content

    init(
        onTap: (() -> Void)?,
        label: String? = nil,
        pressedScale: CGFloat = 1,
        pressedOpacity: Double = 1,
        pressedColor: RGBA? = nil,
        cornerRadius: CGFloat = 0,
        selected: Bool? = nil,
        link: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.onTap = onTap
        self.label = label
        self.pressedScale = pressedScale
        self.pressedOpacity = pressedOpacity
        self.pressedColor = pressedColor
        self.cornerRadius = cornerRadius
        self.selected = selected
        self.link = link
        self.content = content()
    }

    var body: some View {
        SwiftUI.Button(action: { onTap?() }, label: { content })
            .buttonStyle(TapStyle(
                pressedScale: pressedScale,
                pressedOpacity: pressedOpacity,
                pressedColor: pressedColor,
                cornerRadius: cornerRadius
            ))
            .disabled(onTap == nil)
            .modifier(TapSemantics(label: label, selected: selected == true, link: link))
    }
}

private struct TapSemantics: ViewModifier {
    let label: String?
    let selected: Bool
    let link: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        let traits: AccessibilityTraits = [selected ? .isSelected : [], link ? .isLink : .isButton]
        if let label {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
                .accessibilityAddTraits(traits)
        } else if link {
            content.accessibilityRemoveTraits(.isButton).accessibilityAddTraits(traits)
        } else {
            content.accessibilityAddTraits(traits)
        }
    }
}

/// A 44-point icon button: back, close.
struct IconBtn: View {
    /// The icon.
    let xml: String
    /// What VoiceOver says.
    let label: String
    /// Tapped.
    let onTap: () -> Void
    /// The text colour when nil.
    var color: RGBA?

    @Environment(\.flow) private var flow

    var body: some View {
        let p = flow.palette
        Tap(onTap: onTap, label: label, pressedColor: p.surface, cornerRadius: 12) {
            Ico(xml, width: 26, color: color ?? p.text)
                .frame(width: 44, height: 44)
        }
        .offset(x: -10)
    }
}

/// The flow's button: the accent when `primary`, a quiet surface otherwise.
/// Flutter's and React Native's `Button`.
struct ActionButton: View {
    /// What it says.
    let label: String
    /// Tapped.
    let onTap: () -> Void
    /// The main action of the screen.
    var primary = true
    /// An icon before the label.
    var icon: String?
    /// Shown, not tappable.
    var disabled = false
    /// At work: a turning arc in place of the icon, not tappable. Not in
    /// the other SDKs' button, which no screen shows busy today.
    var loading = false

    @Environment(\.flow) private var flow

    var body: some View {
        let p = flow.palette
        let fg = primary ? p.onAcc : p.text
        Tap(onTap: disabled || loading ? nil : onTap, pressedScale: 0.985) {
            HStack(spacing: 10) {
                if loading {
                    Spinner(size: 21, color: fg)
                } else if let icon {
                    Ico(icon, width: 21, color: fg)
                }
                Txt(label, size: 17.5, weight: .medium, color: fg, align: .center)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Rounded(radius: CGFloat(p.radius)).fill((primary ? p.acc : p.surface).color))
            .opacity(disabled ? 0.5 : 1)
        }
    }
}

/// « Sécurisé par VerifNer », with the mark.
struct Secured: View {
    @Environment(\.flow) private var flow

    var body: some View {
        if flow.showSecured {
            let p = flow.palette
            // One line that shrinks a little rather than wrap on a narrow
            // screen or with a large text size.
            HStack(spacing: 6) {
                Txt(flow.t(.secured), size: 14, color: p.soft, maxLines: 1)
                Ico(mark, width: 14, height: 16, color: p.text)
                Txt("VerifNer", size: 14, weight: .medium, maxLines: 1)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        }
    }
}

/// The privacy line under a choice: what the photos are for.
struct Privacy: View {
    /// The organisation lets VerifNer keep photos to improve its models.
    let training: Bool

    @Environment(\.flow) private var flow

    var body: some View {
        HStack(spacing: 8) {
            Ico(VnIcons.shield, width: 17, color: flow.palette.ok)
            Txt(flow.t(training ? .privacyTraining : .privacy), size: 14, color: flow.palette.mid, align: .center)
        }
        .frame(maxWidth: .infinity)
    }
}

/// What the consent line says, and the link under it.
struct ConsentLine: Equatable {
    /// The line.
    let text: String
    /// The link's words and its https address, when there is one.
    let link: (label: String, url: String)?

    static func == (a: ConsentLine, b: ConsentLine) -> Bool {
        a.text == b.text && a.link?.label == b.link?.label && a.link?.url == b.link?.url
    }
}

/// VerifNer's note on what the training copy keeps.
let trainingUrl = "https://docs.verifner.com/reference/data-retention"

/// The consent line: the organisation's name and privacy policy when
/// branded, or VerifNer's note on training.
func consentLine(lang: Lang, training: Bool, brand: Branding?) -> ConsentLine {
    let app = brand?.appName?.trimmingCharacters(in: .whitespacesAndNewlines)
    let branded = !(app ?? "").isEmpty
    let text = branded
        ? Copy.consentBrand.of(lang).replacingOccurrences(of: "{app}", with: app ?? "")
            + (training ? " " + Copy.trainingExtra.of(lang) : "")
        : (training ? Copy.consentTraining : Copy.consent).of(lang)
    // Only an https:// link is opened: the URL comes from the network.
    let privacy = brand?.privacyUrl
    let url = branded
        ? (privacy.map { $0.lowercased().hasPrefix("https://") } == true ? privacy : nil)
        : (training ? trainingUrl : nil)
    return ConsentLine(
        text: text,
        link: url.map { ((branded ? Copy.privacyPolicy : Copy.learnMore).of(lang), $0) }
    )
}

/// The consent line, with the organisation's privacy policy when branded,
/// or VerifNer's note on training. Flutter keeps it with the welcome screen.
struct Consent: View {
    /// The organisation lets VerifNer keep photos to improve its models.
    let training: Bool
    /// The console's branding (Entreprise).
    let brand: Branding?

    @Environment(\.flow) private var flow

    var body: some View {
        let p = flow.palette
        let line = consentLine(lang: flow.lang, training: training, brand: brand)
        VStack(spacing: 2) {
            Txt(line.text, size: 14, color: p.mid, align: .center, height: 20)
            if let link = line.link {
                Tap(onTap: { open(link.url) }, pressedOpacity: 0.6, link: true) {
                    Txt(link.label, size: 14, color: p.acc, align: .center, height: 20, underline: true)
                        .hitSlop(12)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func open(_ url: String) {
        guard let links = flow.links else { return }
        Task { _ = await links.openUrl(url) }
    }
}

extension View {
    /// A touch area `inset` points larger on every side, the layout
    /// unchanged: a 44-point target for a line of text.
    func hitSlop(_ inset: CGFloat) -> some View {
        padding(inset).contentShape(Rectangle()).padding(-inset)
    }
}

/// A list of tips with their icons; `remind` is the quieter list of a
/// photo's checks.
struct Tips: View {
    /// Icon and line.
    let items: [(icon: String, line: Copy)]
    /// The quieter list.
    var remind = false

    @Environment(\.flow) private var flow

    var body: some View {
        let p = flow.palette
        VStack(alignment: .leading, spacing: 14) {
            ForEach(items, id: \.line) { item in
                HStack(spacing: 14) {
                    Ico(item.icon, width: remind ? 18 : 21, color: remind ? p.soft : p.acc)
                        .frame(width: remind ? 32 : 40, height: remind ? 32 : 40)
                        .background(Rounded(radius: remind ? 16 : 12).fill(p.surface.color))
                    Txt(
                        flow.t(item.line),
                        size: remind ? 16.5 : 17,
                        color: remind ? p.mid : p.text
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.top, 22)
    }
}

/// An illustration on its tinted card.
struct Illustration: View {
    /// The drawing.
    let xml: String

    @Environment(\.flow) private var flow

    init(_ xml: String) { self.xml = xml }

    var body: some View {
        Ico(xml, width: 250, height: 156)
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(Rounded(radius: cardRadius(flow.palette)).fill(flow.palette.surface.color))
            .padding(.top, 22)
            .accessibilityHidden(true)
    }
}

/// A small capitalised heading above a group. Flutter's and React Native's
/// `Label`.
struct SectionLabel: View {
    /// What it says.
    let text: String

    @Environment(\.flow) private var flow

    init(_ text: String) { self.text = text }

    var body: some View {
        Txt(text.uppercased(), size: 13, weight: .medium, color: flow.palette.soft, letterSpacing: 0.9)
            .padding(.top, 28)
            .padding(.bottom, 10)
    }
}

/// The progress bar: `share` of the path done, 0 to 100.
struct Bar: View {
    /// Done, 0 to 100.
    let share: Double

    @Environment(\.flow) private var flow

    var body: some View {
        let p = flow.palette
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(p.border.color)
                Capsule()
                    .fill((flow.branded ? p.acc : p.text).color)
                    .frame(width: geo.size.width * barFill(share))
            }
        }
        .frame(height: 4)
        .opacity(flow.showProgress ? 1 : 0)
        .accessibilityHidden(true)
    }
}

/// The share of a bar filled, 0 to 1, from a percentage.
func barFill(_ share: Double) -> CGFloat {
    CGFloat(min(max(share / 100, 0), 1))
}

/// A screen: the top row, a scrolling body with the title and help, and the
/// pinned foot. Flutter's `Screen`, React Native's `Page`.
struct Screen<Content: View, Foot: View>: View {
    /// Progress, 0 to 100.
    let share: Double
    /// The back button; none when nil.
    var onBack: (() -> Void)?
    /// Replaces the progress bar (the welcome screen's language switch).
    var end: AnyView?
    /// No progress bar.
    var hideBar = false
    /// The title.
    var title: String?
    /// One sentence of help.
    var help: String?
    /// Everything centred (the welcome screen).
    var center = false
    /// Kept vertically centred (sending, result, errors).
    var middle = false
    /// The content.
    let content: Content
    /// The actions, above the "secured" line.
    let foot: Foot

    @Environment(\.flow) private var flow
    @Environment(\.flowExit) private var exit

    init(
        share: Double,
        onBack: (() -> Void)? = nil,
        end: AnyView? = nil,
        hideBar: Bool = false,
        title: String? = nil,
        help: String? = nil,
        center: Bool = false,
        middle: Bool = false,
        @ViewBuilder content: () -> Content,
        @ViewBuilder foot: () -> Foot
    ) {
        self.share = share
        self.onBack = onBack
        self.end = end
        self.hideBar = hideBar
        self.title = title
        self.help = help
        self.center = center
        self.middle = middle
        self.content = content()
        self.foot = foot()
    }

    var body: some View {
        let p = flow.palette
        let centred = center || middle
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Group {
                    if let onBack {
                        IconBtn(xml: VnIcons.back, label: flow.t(.back), onTap: onBack)
                    } else if let exit {
                        IconBtn(xml: VnIcons.close, label: flow.t(.close), onTap: exit.run)
                    }
                }
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                if end != nil || hideBar {
                    Spacer(minLength: 0)
                } else {
                    Bar(share: share)
                }
                HStack(spacing: 8) { end }
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            }
            .padding(.horizontal, 16)
            .frame(height: 60)
            GeometryReader { box in
                ScrollView {
                    VStack(alignment: centred ? .center : .leading, spacing: 0) {
                        if let title {
                            Txt(
                                title, size: 27, weight: .medium, color: p.titleColor,
                                align: centred ? .center : .leading, height: 32, letterSpacing: -0.6, header: true
                            )
                            .frame(maxWidth: .infinity, alignment: centred ? .center : .leading)
                        }
                        if let help {
                            Txt(
                                help, size: 17, color: p.mid,
                                align: centred ? .center : .leading, height: 25
                            )
                            .frame(maxWidth: .infinity, alignment: centred ? .center : .leading)
                            .padding(.top, 10)
                        }
                        content
                    }
                    .frame(maxWidth: .infinity, alignment: centred ? .center : .leading)
                    .frame(minHeight: max(0, box.size.height - 32), alignment: middle ? .center : .top)
                    .padding(EdgeInsets(top: 8, leading: 24, bottom: 24, trailing: 24))
                }
            }
            VStack(spacing: 14) {
                foot
                Secured()
            }
            .padding(EdgeInsets(top: 16, leading: 24, bottom: 18, trailing: 24))
        }
        .background(p.bg.color.ignoresSafeArea())
    }
}

extension Screen where Foot == EmptyView {
    /// A screen with no action but the "secured" line.
    init(
        share: Double,
        onBack: (() -> Void)? = nil,
        end: AnyView? = nil,
        hideBar: Bool = false,
        title: String? = nil,
        help: String? = nil,
        center: Bool = false,
        middle: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            share: share, onBack: onBack, end: end, hideBar: hideBar, title: title, help: help,
            center: center, middle: middle, content: content, foot: { EmptyView() }
        )
    }
}

/// A title and its help, centred: the result and error screens.
struct Headline: View {
    /// The title.
    let title: String
    /// One sentence.
    let help: String

    @Environment(\.flow) private var flow

    var body: some View {
        let p = flow.palette
        VStack(spacing: 0) {
            Txt(title, size: 27, weight: .medium, color: p.titleColor, align: .center, height: 32, letterSpacing: -0.6, header: true)
            Txt(help, size: 17, color: p.mid, align: .center, height: 25)
                .padding(.top, 10)
        }
    }
}

/// How a `Disc` reads.
enum Tone: Sendable, Equatable {
    /// Good.
    case ok
    /// Needs a look.
    case warn
    /// Failed.
    case bad
}

/// A disc's wash and ink for `tone`.
func toneColors(_ tone: Tone, _ p: Palette) -> (bg: RGBA, fg: RGBA) {
    switch tone {
    case .ok: return (p.okTint, p.ok)
    case .warn: return (p.warnTint, p.warn)
    case .bad: return (p.badTint, p.bad)
    }
}

/// A coloured disc with an icon: the result and error screens.
struct Disc: View {
    /// The icon.
    let xml: String
    /// Its colours.
    let tone: Tone

    @Environment(\.flow) private var flow

    var body: some View {
        let c = toneColors(tone, flow.palette)
        Ico(xml, width: 34, color: c.fg)
            .frame(width: 72, height: 72)
            .background(Circle().fill(c.bg.color))
            .padding(.bottom, 24)
            .accessibilityHidden(true)
    }
}

/// A turning arc in the accent, the size of a large activity indicator.
struct Spinner: View {
    /// Its box.
    var size: CGFloat = 36
    /// The accent when nil.
    var color: RGBA?

    @Environment(\.flow) private var flow
    @State private var turning = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.75)
            .stroke((color ?? flow.palette.acc).color, style: StrokeStyle(lineWidth: size / 9, lineCap: .round))
            .padding(size / 18)
            .frame(width: size, height: size)
            .rotationEffect(.degrees(turning ? 360 : 0))
            .animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: turning)
            .onAppear { turning = true }
            .accessibilityElement()
            .accessibilityLabel(flow.t(.pcChecking))
    }
}

/// Where a logo comes from.
enum LogoSource: Equatable {
    /// An image inside a `data:image/…;base64,` URL.
    case data(Data)
    /// An https image.
    case remote(URL)
}

/// The logo's source: a base64 data URL or an https link; anything else
/// is not shown.
func logoSource(_ uri: String?) -> LogoSource? {
    guard let uri, !uri.isEmpty else { return nil }
    if uri.hasPrefix("data:image/") {
        guard let comma = uri.firstIndex(of: ","), uri[..<comma].hasSuffix(";base64"),
              let data = Data(base64Encoded: String(uri[uri.index(after: comma)...])) else { return nil }
        return .data(data)
    }
    guard isHttps(uri), let url = URL(string: uri.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
    return .remote(url)
}

/// What tops the welcome screen.
enum LogoArt: Equatable {
    /// The organisation's logo (Entreprise branding).
    case image(LogoSource)
    /// The first letter of its public name, on the accent, when it has no
    /// logo.
    case initial(String)
    /// No branding: `welcomeIllustration`, drawn without a card.
    case illustration
}

/// The logo when its URL is one shown, else the name's initial, else the
/// illustration.
func logoArt(uri: String?, name: String?) -> LogoArt {
    if let source = logoSource(uri) { return .image(source) }
    if let first = name?.trimmingCharacters(in: .whitespacesAndNewlines).first {
        return .initial(String(first).uppercased())
    }
    return .illustration
}

/// The organisation's logo (Entreprise branding), its initial, or the
/// welcome illustration.
struct Logo: View {
    /// An https or data URL.
    var uri: String?
    /// The organisation's public name.
    var name: String?

    @Environment(\.flow) private var flow

    var body: some View {
        let p = flow.palette
        switch logoArt(uri: uri, name: name) {
        case let .image(source):
            Group {
                switch source {
                case let .data(data):
                    if let image = UIImage(data: data) {
                        Image(uiImage: image).resizable().scaledToFit()
                    }
                case let .remote(url):
                    AsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFit() }
                    }
                }
            }
            .frame(width: 200, height: 64)
            .accessibilityElement()
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel(name ?? "")
            .padding(.top, 12)
            .padding(.bottom, 20)
        case let .initial(initial):
            Txt(initial, size: 24, weight: .medium, color: p.onAcc)
                .frame(width: 56, height: 56)
                .background(Circle().fill(p.acc.color))
                .padding(.top, 12)
                .padding(.bottom, 20)
        case .illustration:
            // The drawing area of the other screens' illustrations, without
            // their card. Decoration: the title says what happens.
            Ico(welcomeIllustration, width: 224, height: 140)
                .accessibilityHidden(true)
                .padding(.bottom, 14)
        }
    }
}

/// Letter spacing on a text field, where iOS 16 has it.
private struct Kerning: ViewModifier {
    let value: CGFloat?

    func body(content: Content) -> some View {
        if #available(iOS 16, *), let value {
            content.kerning(value)
        } else {
            content
        }
    }
}

/// What a field keeps of what was typed: digits only for the number pad,
/// and no more than `maxLength` characters.
func fieldFilter(_ text: String, digits: Bool, maxLength: Int?) -> String {
    var out = digits ? String(text.filter { $0.isASCII && $0.isNumber }) : text
    if let maxLength, out.count > maxLength { out = String(out.prefix(maxLength)) }
    return out
}

/// A one-line text field on the surface colour, with a placeholder.
struct Field: View {
    /// The text.
    @Binding var text: String
    /// Shown while empty.
    var placeholder: String?
    /// What VoiceOver says.
    var label: String?
    /// The number pad.
    var digits = false
    /// Capital letters.
    var capitals = false
    /// The most characters.
    var maxLength: Int?
    /// Font size.
    var size: CGFloat = 16.5
    /// Letter spacing.
    var letterSpacing: CGFloat?
    /// Each change.
    var onChanged: ((String) -> Void)?
    /// The keyboard's action key reads "search".
    var search = false

    @Environment(\.flow) private var flow
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var focused: Bool

    var body: some View {
        let p = flow.palette
        let font = Font(flowFont(family: flow.fontFamily, size: scaledSize(size, for: typeSize), weight: .regular))
        ZStack(alignment: .leading) {
            if let placeholder, text.isEmpty {
                Text(placeholder)
                    .font(font)
                    .kerning(letterSpacing ?? 0)
                    .foregroundColor(p.soft.color)
                    .lineLimit(1)
                    .accessibilityHidden(true)
            }
            TextField("", text: $text)
                .font(font)
                .foregroundColor(p.text.color)
                .tint(p.acc.color)
                .modifier(Kerning(value: letterSpacing))
                .keyboardType(digits ? .numberPad : .default)
                .textInputAutocapitalization(capitals ? .characters : .never)
                .disableAutocorrection(true)
                .submitLabel(search ? .search : .done)
                .focused($focused)
                .onSubmit { focused = false }
                .accessibilityLabel(label ?? placeholder ?? "")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .background(Rounded(radius: fieldRadius(p)).fill(p.surface.color))
        .overlay(Rounded(radius: fieldRadius(p)).stroke(p.border.color, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .onChange(of: text) { new in
            let kept = fieldFilter(new, digits: digits, maxLength: maxLength)
            if kept != new {
                text = kept
                return
            }
            onChanged?(kept)
        }
    }
}
