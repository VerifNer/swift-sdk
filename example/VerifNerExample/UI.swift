// The few pieces Nafa's screens are made of.
import SwiftUI

/// Text in Nafa's style. `height` is the line height in points.
struct T: View {
    var text: String
    var size: CGFloat = 15
    var weight: Font.Weight = .regular
    var color: Color = C.text
    var height: CGFloat?
    var mono = false

    init(_ text: String, size: CGFloat = 15, weight: Font.Weight = .regular, color: Color = C.text,
         height: CGFloat? = nil, mono: Bool = false) {
        self.text = text
        self.size = size
        self.weight = weight
        self.color = color
        self.height = height
        self.mono = mono
    }

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: weight, design: mono ? .monospaced : .default))
            .foregroundColor(color)
            .lineSpacing(height.map { max(0, $0 - size * 1.2) } ?? 0)
            .fixedSize(horizontal: false, vertical: true)
    }
}

enum ButtonKind { case primary, outline, ghost }

/// A full-width, rounded button.
struct NafaButton: View {
    var label: String
    var kind: ButtonKind = .primary
    var busy = false
    var disabled = false
    var action: () -> Void

    init(_ label: String, kind: ButtonKind = .primary, busy: Bool = false, disabled: Bool = false,
         action: @escaping () -> Void) {
        self.label = label
        self.kind = kind
        self.busy = busy
        self.disabled = disabled
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                if busy {
                    Spinner(color: kind == .primary ? C.onAccent : C.text)
                } else {
                    T(label,
                      size: kind == .ghost ? 13 : 16,
                      weight: kind == .ghost ? .regular : .semibold,
                      color: kind == .primary ? C.onAccent : kind == .ghost ? C.mid : C.text)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: kind == .ghost ? 44 : 54)
            .padding(.horizontal, 20)
            .background(Capsule().fill(kind == .primary ? C.accent : Color.clear))
            .overlay(Capsule().strokeBorder(kind == .outline ? C.line : Color.clear))
            .contentShape(Capsule())
        }
        .buttonStyle(Pressed())
        .disabled(disabled || busy)
        .opacity(disabled ? 0.4 : 1)
        .accessibilityLabel(label)
    }
}

/// Dims a little while pressed.
struct Pressed: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.85 : 1)
    }
}

/// The account's state, as the server holds it. Colour plus icon plus words.
struct StatusBadge: View {
    var status: AccountStatus

    var body: some View {
        let (label, fg, bg, icon): (String, Color, Color, Ic) = switch status {
        case .unverified: ("Identité non vérifiée", C.warn, C.warnBg, .alert)
        case .pending: ("Vérification en cours", C.info, C.infoBg, .clock)
        case .review: ("En cours d’examen", C.info, C.infoBg, .clock)
        case .verified: ("Identité vérifiée", C.ok, C.okBg, .shield)
        case .rejected: ("Non confirmée", C.bad, C.badBg, .alert)
        }
        HStack(spacing: 6) {
            Glyph(icon, color: fg, size: 14)
            T(label, size: 13, weight: .semibold, color: fg)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(bg))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

/// A spinning arc.
struct Spinner: View {
    var color: Color = C.text
    var size: CGFloat = 20
    @State private var turning = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.75)
            .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            .padding(1.5)
            .frame(width: size, height: size)
            .rotationEffect(.degrees(turning ? 360 : 0))
            .animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: turning)
            .onAppear { turning = true }
    }
}

/// The icons, drawn on a 24-unit grid with a 2-unit round stroke.
enum Ic {
    case shield, clock, alert, check, phone, arrow, user, close, send, cash, card
}

struct Glyph: View {
    var icon: Ic
    var color: Color = C.text
    var size: CGFloat = 18

    init(_ icon: Ic, color: Color = C.text, size: CGFloat = 18) {
        self.icon = icon
        self.color = color
        self.size = size
    }

    var body: some View {
        GlyphShape(icon: icon)
            .stroke(color, style: StrokeStyle(lineWidth: icon == .check ? 2.6 : 2, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

private struct GlyphShape: Shape {
    var icon: Ic

    func path(in rect: CGRect) -> Path {
        var p = Path()
        func lines(_ strokes: [[CGFloat]]) {
            for s in strokes {
                p.move(to: CGPoint(x: s[0], y: s[1]))
                for i in stride(from: 2, to: s.count, by: 2) {
                    p.addLine(to: CGPoint(x: s[i], y: s[i + 1]))
                }
            }
        }
        func rrect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) {
            p.addRoundedRect(in: CGRect(x: x, y: y, width: w, height: h), cornerSize: CGSize(width: r, height: r))
        }
        func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
            p.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
        }
        switch icon {
        case .shield:
            p.move(to: CGPoint(x: 12, y: 3))
            p.addLine(to: CGPoint(x: 19, y: 6))
            p.addLine(to: CGPoint(x: 19, y: 12))
            p.addCurve(to: CGPoint(x: 12, y: 21), control1: CGPoint(x: 19, y: 16.2), control2: CGPoint(x: 16, y: 19.4))
            p.addCurve(to: CGPoint(x: 5, y: 12), control1: CGPoint(x: 8, y: 19.4), control2: CGPoint(x: 5, y: 16.2))
            p.addLine(to: CGPoint(x: 5, y: 6))
            p.closeSubpath()
            lines([[8.5, 12, 11, 14.5, 15.5, 9.5]])
        case .clock:
            circle(12, 12, 9)
            lines([[12, 7, 12, 12, 15, 14]])
        case .alert:
            circle(12, 12, 9)
            lines([[12, 7, 12, 13], [12, 16.5, 12, 17]])
        case .check:
            lines([[5, 12.5, 9.5, 17, 19, 7.5]])
        case .phone:
            rrect(7, 3, 10, 18, 2)
            lines([[11, 18, 13, 18]])
        case .arrow:
            lines([[4, 12, 14, 12], [10, 7, 15, 12, 10, 17], [18, 5, 18, 19]])
        case .user:
            circle(12, 9, 3.5)
            p.move(to: CGPoint(x: 5.5, y: 20))
            p.addCurve(to: CGPoint(x: 12, y: 15), control1: CGPoint(x: 6.5, y: 16.5), control2: CGPoint(x: 9.1, y: 15))
            p.addCurve(to: CGPoint(x: 18.5, y: 20), control1: CGPoint(x: 14.9, y: 15), control2: CGPoint(x: 17.5, y: 16.5))
        case .close:
            lines([[6, 6, 18, 18], [18, 6, 6, 18]])
        case .send:
            lines([[4, 12, 20, 5, 14, 21, 11, 15, 4, 12]])
        case .cash:
            rrect(3, 6, 18, 12, 2)
            circle(12, 12, 2.5)
        case .card:
            rrect(3, 5.5, 18, 13, 2)
            lines([[3, 10, 21, 10], [7, 15, 10, 15]])
        }
        return p.applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24))
    }
}

/// Choices in a row that wraps, one of them picked.
struct Chips<V: Hashable>: View {
    var options: [(V, String)]
    var value: V
    var pick: (V) -> Void

    var body: some View {
        if #available(iOS 16.0, *) {
            WrapLayout(spacing: 8) { chips }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { chips }
            }
        }
    }

    private var chips: some View {
        ForEach(options, id: \.0) { code, text in
            let on = code == value
            Button { pick(code) } label: {
                T(text, size: 13, weight: .semibold, color: on ? C.onAccent : C.text)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(Capsule().fill(on ? C.accent : Color.clear))
                    .overlay(Capsule().strokeBorder(on ? C.accent : C.line))
                    .contentShape(Capsule())
            }
            .buttonStyle(Pressed())
            .accessibilityAddTraits(on ? [.isSelected] : [])
        }
    }
}

/// Lays its children out left to right, on as many lines as they need.
@available(iOS 16.0, *)
struct WrapLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = arrange(subviews, width: width)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let used = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? used, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for i in row.items {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row {
        var items: [Int] = []
        var y: CGFloat = 0
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            let next = row.items.isEmpty ? size.width : row.width + spacing + size.width
            if !row.items.isEmpty, next > width {
                let y = row.y + row.height + spacing
                rows.append(row)
                row = Row(y: y)
                row.width = size.width
            } else {
                row.width = next
            }
            row.items.append(i)
            row.height = max(row.height, size.height)
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}
