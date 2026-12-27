import Noyau
import SwiftUI

private typealias Metric = IslandLayout.Metric

/// L'encoche qui s'étire : droite en haut, avec deux petites courbes qui rejoignent le bord de l'écran.
private struct NotchShape: Shape {
    var ear: CGFloat
    var radius: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(ear, radius) }
        set { (ear, radius) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        let radius = min(radius, rect.height / 2, rect.width / 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX - ear, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX + ear, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY + ear), radius: ear)
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY), radius: radius)
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.minY), radius: radius)
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.minX - ear, y: rect.minY), radius: ear)
        path.closeSubpath()
        return path
    }
}

struct IslandView: View {
    @ObservedObject var model: IslandModel
    let layout: IslandLayout
    let style: IslandStyle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var form: IslandLayout.Form { model.phase.form }
    private var isOpen: Bool { if case .open = form { true } else { false } }

    var body: some View {
        let frame = layout.frame(form, style)
        // Une phase remplace l'autre : le contenu fond pendant que la forme s'étire.
        ZStack(alignment: .top) { content.transition(.opacity) }
            .frame(width: frame.width, height: frame.height, alignment: .top)
            .modifier(IslandSurface(style: style, isAttached: layout.isAttached(form, style), isOpen: isOpen))
            // L'encoche noire rentre dans l'encoche réelle. Tout le reste s'efface.
            .opacity(form == .hidden && !(style == .dark && layout.notch != nil) ? 0 : 1)
            .offset(y: layout.screen.maxY - frame.maxY)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.2), value: model.phase)
            .animation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.3), value: model.confirmedID)
            .ignoresSafeArea()
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .idle: Color.clear
        case .compact(let notice):
            CompactRow(source: notice.source) {
                Text(notice.code.display).monospacedDigit().accessibilityLabel(notice.code.spelled)
            }
        case .copied(let notice):
            CompactRow(source: notice.source) { CopiedLabel(size: 11).foregroundStyle(Palette.green(style)) }
        case .expanded(let notices):
            panel(title: notices.count > 1 ? "\(notices.count) codes" : notices[0].source.name, expiry: notices[0].expiresAt) {
                ForEach(notices) { notice in
                    CodeRow(notice: notice, isLatest: notice.id == notices[0].id, isConfirmed: notice.id == model.confirmedID, style: style) { model.copy(notice.id) }
                }
            }
        case .alert(let source):
            panel(title: source.name, expiry: nil) { AlertRow(source: source, style: style) { model.repair(source) } }
        }
    }

    /// De part et d'autre de l'encoche, la source et le temps restant. Sans encoche, les lignes seules.
    @ViewBuilder private func panel(title: String, expiry: Date?, @ViewBuilder rows: () -> some View) -> some View {
        let isAttached = layout.isAttached(form, style)
        VStack(spacing: 0) {
            if isAttached {
                HStack {
                    Text(title)
                    Spacer()
                    if let expiry {
                        TimelineView(.periodic(from: .now, by: 5)) { Text("\(max(1, Int((expiry.timeIntervalSince($0.date) / 60).rounded(.up)))) min") }
                    }
                }
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.55))
                .padding(.horizontal, Metric.margin)
                .frame(height: layout.notch?.height)
            }
            VStack(spacing: Metric.spacing, content: rows)
                .padding(.horizontal, Metric.margin)
                .padding(.top, isAttached ? Metric.underNotch : Metric.margin)
        }
    }
}

private struct IslandSurface: ViewModifier {
    let style: IslandStyle
    let isAttached: Bool
    let isOpen: Bool

    @ViewBuilder func body(content: Content) -> some View {
        let rounded = RoundedRectangle(cornerRadius: isOpen ? 26 : 16, style: .continuous)
        if style == .glass {
            content.clipShape(rounded).glassEffect(.regular, in: rounded)
        } else if isAttached {
            dark(content, NotchShape(ear: isOpen ? 10 : 6, radius: isOpen ? 26 : 12))
        } else {
            dark(content, rounded)
        }
    }

    private func dark(_ content: Content, _ shape: some Shape) -> some View {
        content.clipShape(shape)
            .background { shape.fill(.black).shadow(color: .black.opacity(isOpen ? 0.4 : 0), radius: 18, y: 10) }
            .environment(\.colorScheme, .dark)
    }
}

private enum Palette {
    /// « .secondary » se lit mal sur le verre sombre.
    static let quiet = Color.primary.opacity(0.65)

    static func green(_ style: IslandStyle) -> Color {
        let light = NSColor(red: 0.19, green: 0.82, blue: 0.35, alpha: 1), deep = NSColor(red: 0.04, green: 0.42, blue: 0.17, alpha: 1)
        guard style == .glass else { return Color(nsColor: light) }
        // Sur le verre clair, le vert de macOS est trop pâle pour du petit texte.
        return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? light : deep })
    }
}

private struct CompactRow<Trailing: View>: View {
    let source: NoticeSource
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 0) {
            SourceIcon(source: source, size: 20)
            Spacer(minLength: 4)
            trailing.font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: Metric.wing - 16, alignment: .trailing)
        }
        .padding(.leading, 8)
        .padding(.trailing, 12)
        .frame(maxHeight: .infinity)
    }
}

private struct CodeRow: View {
    let notice: CodeNotice
    let isLatest: Bool
    let isConfirmed: Bool
    let style: IslandStyle
    let copy: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            SourceIcon(source: notice.source, size: 48)
            VStack(alignment: .leading, spacing: 0) {
                Text(notice.sender).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.quiet).lineLimit(1).frame(height: 16)
                Text(notice.code.display).font(.system(size: 26, weight: .bold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
                    .frame(height: 32).accessibilityLabel(notice.code.spelled)
            }
            Spacer(minLength: 0)
            Button(action: copy) {
                if isConfirmed { CopiedLabel(size: 11).transition(.opacity) } else { Text("Copier").transition(.opacity) }
            }
            .buttonStyle(IslandButton(kind: isConfirmed ? .done : isLatest ? .main : .secondary, style: style))
            .allowsHitTesting(!isConfirmed)
            .accessibilityLabel(isConfirmed ? "Code copié" : "Copier le code de \(notice.sender)")
        }
        .frame(height: Metric.row)
    }
}

private struct AlertRow: View {
    let source: NoticeSource
    let style: IslandStyle
    let repair: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            SourceIcon(source: source, size: 48).overlay(alignment: .bottomTrailing) {
                Image(systemName: "exclamationmark.circle.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(.black, .orange).offset(x: 4, y: 4)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(source == .gmail ? "Gmail ne répond plus" : "Messages est illisible").fontWeight(.semibold)
                Text(source == .gmail ? "Autorise-le de nouveau." : "L’accès a été retiré.").foregroundStyle(Palette.quiet)
            }
            .font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Button(source == .gmail ? "Reconnecter" : "Autoriser", action: repair).buttonStyle(IslandButton(kind: .main, style: style))
        }
        .frame(height: Metric.row)
    }
}

/// La coche se trace, comme dans les confirmations de macOS.
private struct CopiedLabel: View {
    let size: CGFloat
    @State private var isHidden = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "checkmark").font(.system(size: size, weight: .bold))
                .symbolEffect(.drawOn, isActive: isHidden && !reduceMotion)
            Text("Copié")
        }
        .onAppear { isHidden = false }
    }
}

private struct IslandButton: ButtonStyle {
    enum Kind { case main, secondary, done }
    let kind: Kind
    let style: IslandStyle

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold)).lineLimit(1).fixedSize()
            .foregroundStyle(ink)
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(fill, in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule())
    }

    private var ink: Color {
        switch kind {
        case .main: style == .dark ? .black : .white
        case .secondary: .primary
        case .done: style == .dark ? .black : .white
        }
    }

    private var fill: Color {
        switch kind {
        case .main: style == .dark ? .white : .accentColor
        case .secondary: .primary.opacity(style == .dark ? 0.18 : 0.12)
        // En verre, un vert plus foncé : le blanc doit y rester lisible.
        case .done: style == .dark ? Palette.green(.dark) : Color(red: 0.1, green: 0.5, blue: 0.24)
        }
    }
}

private extension DetectedCode {
    /// VoiceOver lirait sinon « quatre cent quatre-vingt-deux mille ».
    var spelled: String { value.map(String.init).joined(separator: " ") }
}
