import Noyau
import SwiftUI

private typealias Metric = IslandLayout.Metric

/// Le dessin d'un écran : un panneau noir qui prolonge l'encoche, ou des gouttes sous la barre des menus.
struct IslandView: View {
    @ObservedObject var model: IslandModel
    let layout: IslandLayout
    let style: IslandStyle
    /// La fenêtre, en coordonnées de macOS : elle ne bouge pas, tout s'y place en points fixes.
    let window: CGRect
    /// Une fenêtre s'ouvre avec le code déjà reçu : partir de rien, pour que son arrivée s'anime aussi.
    @State private var hasAppeared = false
    /// Les codes ouverts juste avant le changement en cours.
    @State private var openRows = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isAttached = layout.isAttached(style)
        let phase = hasAppeared ? model.island.phase(isAttached: isAttached) : .idle
        let rect = inWindow(layout.frame(phase, style))
        ZStack(alignment: .topLeading) {
            if isAttached {
                NotchIsland(model: model, phase: phase, copied: model.island.copiedAlone, rect: rect, notch: inWindow(layout.frame(.idle, style)))
            } else {
                Drops(model: model, phase: phase, copied: model.island.copiedAlone, rect: rect, style: style)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(reduceMotion ? nil : motion(phase), value: phase)
        .onChange(of: phase) { openRows = $1.rows }
        .onAppear { hasAppeared = true }
        .ignoresSafeArea()
    }

    private func inWindow(_ frame: CGRect) -> CGRect {
        CGRect(x: frame.minX - window.minX, y: window.maxY - frame.maxY, width: frame.width, height: frame.height)
    }

    /// Un léger rebond en s'ouvrant, aucun en se repliant ou quand un code s'en va.
    private func motion(_ phase: Island.Phase) -> Animation {
        switch phase {
        case .expanded, .alert: phase.rows < openRows ? .close : .open
        default: .close
        }
    }
}

private extension Animation {
    static let open = Animation.spring(duration: 0.42, bounce: 0.16)
    static let close = Animation.spring(duration: 0.4, bounce: 0)
}

// MARK: - Autour de l'encoche

/// L'encoche qui s'étire : droite en haut, avec deux petites courbes qui rejoignent le bord de l'écran.
private struct NotchShape: Shape {
    var rect: CGRect
    var ear: CGFloat
    var radius: CGFloat
    /// Pour le liseré : ouvert en haut, et rentré d'autant de points.
    var inset: CGFloat?

    var animatableData: AnimatablePair<CGRect.AnimatableData, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(rect.animatableData, AnimatablePair(ear, radius)) }
        set {
            rect.animatableData = newValue.first
            (ear, radius) = (newValue.second.first, newValue.second.second)
        }
    }

    func path(in _: CGRect) -> Path {
        let inset = inset ?? 0
        let left = rect.minX + inset, right = rect.maxX - inset, top = rect.minY - inset, bottom = rect.maxY - inset
        let ear = ear + inset, radius = max(0, min(radius, rect.height / 2, rect.width / 2) - inset)
        var path = Path()
        path.move(to: CGPoint(x: left - ear, y: top))
        path.addArc(tangent1End: CGPoint(x: left, y: top), tangent2End: CGPoint(x: left, y: top + ear), radius: ear)
        path.addArc(tangent1End: CGPoint(x: left, y: bottom), tangent2End: CGPoint(x: right, y: bottom), radius: radius)
        path.addArc(tangent1End: CGPoint(x: right, y: bottom), tangent2End: CGPoint(x: right, y: top), radius: radius)
        path.addArc(tangent1End: CGPoint(x: right, y: top), tangent2End: CGPoint(x: right + ear, y: top), radius: ear)
        if self.inset == nil { path.closeSubpath() }
        return path
    }
}

private struct NotchIsland: View {
    let model: IslandModel
    let phase: Island.Phase
    /// Les codes que l'app a copiés seule : déjà prêts à coller, ils n'ont pas d'anneau.
    let copied: Set<String>
    let rect: CGRect
    /// L'encoche elle-même : le contenu en sort et y rentre.
    let notch: CGRect

    /// Le code affiché en petit, ou en train de remonter dans l'encoche.
    private enum Place: Equatable {
        case row(Int), compact, returning, checked

        var row: Int? { if case .row(let index) = self { index } else { nil } }
    }

    private var isOpen: Bool {
        switch phase {
        case .expanded, .alert: true
        default: false
        }
    }

    private var cards: [(notice: CodeNotice, place: Place)] {
        switch phase {
        case .idle, .alert: []
        case .expanded(let notices, _): notices.enumerated().map { ($1, .row($0)) }
        case .compact(let notices, _): notices.prefix(1).map { ($0, .compact) }
        case .returning(let notice): [(notice, .returning)]
        case .checked(let notice): [(notice, .checked)]
        }
    }

    private var title: String? {
        switch phase {
        case .expanded(let notices, _): notices.count > 1 ? "\(notices.count) codes" : notices.first?.source.name
        case .alert(let source): source.name
        default: nil
        }
    }

    /// Le dernier code affiché rentre dans l'encoche. S'il en reste un autre, il lui laisse la place.
    private var isLast: Bool {
        switch phase {
        case .expanded(let notices, _), .compact(let notices, _): notices.count == 1
        default: model.island.notices.isEmpty
        }
    }

    var body: some View {
        // Sans contenu, la forme se confond avec l'encoche.
        let isEmpty = phase == .idle
        let ear: CGFloat = isOpen ? 10 : isEmpty ? 0 : 6, radius: CGFloat = isOpen ? 26 : isEmpty ? 10 : 12
        let shape = NotchShape(rect: rect, ear: ear, radius: radius)
        ZStack(alignment: .topLeading) {
            if let title {
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.quiet)
                    .place(CGRect(x: rect.minX + Metric.margin, y: 0, width: Metric.header - Metric.margin, height: notch.height), .leading)
                    .id(title)
                    .transition(.focus(CGRect(x: rect.minX + Metric.margin, y: 0, width: Metric.header - Metric.margin, height: notch.height), .detail))
            }
            if case .expanded(let notices, _) = phase {
                ForEach(1..<max(1, notices.count), id: \.self) { index in
                    Capsule().fill(.white.opacity(0.2))
                        .place(CGRect(x: rect.minX + Metric.margin + textInset, y: rowTop(index) - Metric.spacing / 2 - 1, width: rect.width - 2 * Metric.margin - textInset, height: 2), .center, .detail)
                }
            }
            ForEach(cards, id: \.notice.id) { card($0.notice, $0.place) }
            if case .compact(let notices, let isCopied) = phase, let notice = notices.first {
                let senderRect = CGRect(x: rect.minX + 40, y: 0, width: 84, height: rect.height)
                SmallSender(notice: notice, isCopied: isCopied, style: .dark)
                    .place(senderRect, .leading)
                    .id(notice.id)
                    .transition(.focus(senderRect, .init(in: 0.24, after: 0.28, out: 0.08)))
            }
            if case .alert(let source) = phase {
                AlertRow(source: source, style: .dark) { model.repair(source) }
                    .place(CGRect(x: rect.minX + Metric.margin, y: rowTop(0), width: rect.width - 2 * Metric.margin, height: Metric.row), .center, .detail)
            }
            if case .expanded(_, let mark?) = phase {
                Outline(duration: 0.6, bounds: rect.insetBy(dx: -12, dy: 0)) {
                    NotchShape(rect: rect, ear: ear, radius: radius, inset: 1.25).stroke(Palette.green(.dark), lineWidth: 2.5)
                }
                .id(mark.id)
                .transition(.fade(in: 0, out: 0.08))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipShape(shape)
        .background { shape.fill(.black).shadow(color: .black.opacity(isOpen ? 0.4 : 0), radius: 18, y: 10) }
        .environment(\.colorScheme, .dark)
    }

    /// Le texte commence après l'anneau : 48 points, puis un vide.
    private let textInset: CGFloat = 57

    private func rowTop(_ index: Int) -> CGFloat {
        notch.height + Metric.underNotch + CGFloat(index) * (Metric.row + Metric.spacing)
    }

    /// Chaque élément garde son identité d'une phase à l'autre : il glisse vers sa nouvelle place.
    @ViewBuilder private func card(_ notice: CodeNotice, _ place: Place) -> some View {
        let row = place.row
        let top = rowTop(row ?? 0), left = rect.minX + (row == nil ? 12 : Metric.margin), right = rect.maxX - (row == nil ? 12 : Metric.margin)
        let mark = phase.mark(on: notice)
        // Pas de ZStack : chaque élément doit arriver et partir à sa façon, et seule la vue la plus haute s'anime.
        Group {
            if row != nil {
                Color.clear.contentShape(Rectangle()).onTapGesture { if mark == nil { model.copy(notice.id, staysOpen: false) } }
                    .place(CGRect(x: left, y: top, width: right - left, height: Metric.row))
                    .accessibilityHidden(true)
                if !copied.contains(notice.id) {
                    Ring(notice: notice, beats: mark == nil, icon: 36, logos: model.logos, settings: model.settings)
                        .place(CGRect(x: left, y: top - 2, width: 48, height: 48), .center, .detail)
                }
                Sender(notice: notice, hasRing: !copied.contains(notice.id))
                    .place(CGRect(x: left + textInset, y: top, width: right - left - textInset - 90, height: 16), .leading, .detail)
                CopyButton(notice: notice, isLatest: row == 0, isConfirmed: mark?.isConfirmed == true, height: 32, style: .dark) { model.copy(notice.id, staysOpen: false) }
                    .place(CGRect(x: right - 110, y: top + 6, width: 110, height: 32), .trailing, .detail)
            }
            let icon: CGFloat = row == nil ? 20 : 36
            // Au centre de l'anneau, même quand il n'y en a pas : les codes restent alignés.
            let iconRect = CGRect(x: row == nil ? left : left + 6, y: row == nil ? (rect.height - icon) / 2 : top + 4, width: icon, height: icon)
            SenderIcon(notice: notice, size: icon, messagesRadius: row == nil ? 5 : 18, hasBadge: row != nil, logos: model.logos, settings: model.settings)
                .place(iconRect)
                .transition(travel(iconRect, from: CGPoint(x: notch.minX + 22, y: notch.midY), scale: 20 / icon, anchor: .center, row))
            if place != .checked {
                let width: CGFloat = row == nil ? 110 : right - left - textInset - 90
                let isTrailing = place == .compact
                let codeRect = CGRect(x: isTrailing ? right - width : left + (row == nil ? 28 : textInset), y: row == nil ? 0 : top + 16, width: width, height: row == nil ? rect.height : 28)
                Text(notice.code.display).codeFont(size: row == nil ? 14 : 26, weight: row == nil ? .semibold : .bold).foregroundStyle(.white)
                    .accessibilityLabel(notice.code.spelled)
                    .place(codeRect, isTrailing ? .trailing : .leading)
                    // Six chiffres en petit font une soixantaine de points : centrés, ils sont cachés par l'encoche.
                    .transition(travel(codeRect, from: CGPoint(x: notch.midX + (isTrailing ? 30 : -30), y: notch.midY), scale: row == nil ? 1 : 14 / 26, anchor: isTrailing ? .trailing : .leading, row))
            }
            if place == .compact, case .compact(let notices, _) = phase, notices.count > 1 {
                // À gauche du code, du côté de l'encoche.
                HStack(spacing: 8) {
                    Text("+\(notices.count - 1)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.quiet)
                        .accessibilityLabel(notices.count == 2 ? "et un autre code" : "et \(notices.count - 1) autres codes")
                    Text(notice.code.display).codeFont(size: 14, weight: .semibold).hidden()
                }
                .place(CGRect(x: right - 124, y: 0, width: 124, height: rect.height), .trailing)
                .transition(.fade(in: 0.2, after: 0.25, out: 0.08))
            }
            if place == .returning || place == .checked {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                    if place == .returning { Text("Copié").font(.system(size: 13, weight: .semibold)).fixedSize().transition(.fade(in: 0.1, out: 0.06)) }
                }
                .foregroundStyle(Palette.green(.dark))
                .place(CGRect(x: right - 80, y: 0, width: 80, height: rect.height), .trailing)
                .transition(.fade(in: 0.16, after: 0.1, leaving: isLast ? .slide(x: notch.maxX - rect.maxX) : nil, out: 0.12))
            }
        }
    }

    /// L'icône et le code sortent de l'encoche en grandissant, et y rentrent. Les codes suivants apparaissent à leur place.
    private func travel(_ rect: CGRect, from start: CGPoint, scale: CGFloat, anchor: UnitPoint, _ row: Int?) -> AnyTransition {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return .identity }
        if let row, row > 0 { return .focus(rect, .detail) }
        let end = CGPoint(x: rect.minX + rect.width * anchor.x, y: rect.midY)
        let hidden = AnyTransition.modifier(active: Travel(rect: rect, anchor: anchor, scale: scale, offset: CGSize(width: start.x - end.x, height: start.y - end.y)),
                                            identity: Travel(rect: rect, anchor: anchor, scale: 1, offset: .zero))
        return .asymmetric(insertion: hidden.animation(isOpen ? .open : .close), removal: isLast ? hidden.animation(.close) : .opacity.animation(.linear(duration: 0.1)))
    }
}

// MARK: - Les gouttes

private struct Drops: View {
    let model: IslandModel
    let phase: Island.Phase
    /// Les codes que l'app a copiés seule : déjà prêts à coller, ils n'ont pas d'anneau.
    let copied: Set<String>
    let rect: CGRect
    let style: IslandStyle

    private var notices: [CodeNotice] {
        switch phase {
        case .expanded(let notices, _): notices
        case .compact(let notices, _): Array(notices.prefix(1))
        default: []
        }
    }

    private var compact: Drop.Compact? {
        guard case .compact(let notices, let isCopied) = phase else { return nil }
        return .init(others: notices.count - 1, isCopied: isCopied)
    }

    var body: some View {
        // Un élément supprimé garde sa place pendant qu'il s'efface.
        ZStack(alignment: .topLeading) {
            ForEach(Array(notices.enumerated()), id: \.element.id) { index, notice in
                // La même goutte dans les deux tailles : elle rétrécit et grandit, au lieu de partir et de revenir.
                let mark = phase.mark(on: notice), size = compact == nil ? Metric.drop : rect.size
                Drop(model: model, notice: notice, compact: compact, hasRing: !copied.contains(notice.id), isLatest: index == 0, mark: mark, size: size, style: style) {
                    if compact == nil { model.copy(notice.id, staysOpen: true) }
                }
                .offset(x: rect.minX, y: rect.minY + CGFloat(index) * (Metric.drop.height + Metric.dropSpacing))
                // Elle n'arrive en petit qu'à la place d'une autre, qui remonte : sur place, pour ne pas la croiser.
                .transition(index == 0 ? .drop(insertion: compact == nil ? nil : .fade(in: 0.2, out: 0), distance: distance(size.height)) : .lowerDrop(isCopied: mark != nil))
                // Une goutte copiée sous une autre remonte derrière elle.
                .zIndex(Double(-index))
            }
            if case .alert(let source) = phase {
                AlertRow(source: source, style: style) { model.repair(source) }
                    .padding(.leading, 12).padding(.trailing, 16)
                    .frame(width: rect.width, height: rect.height)
                    .modifier(DropSurface(style: style))
                    .offset(x: rect.minX, y: rect.minY)
                    .transition(.drop(distance: distance(rect.height)))
                    .zIndex(-1)
            }
        }
    }

    /// De sa place jusqu'au-dessus de l'écran, ombre comprise.
    private func distance(_ height: CGFloat) -> CGFloat { rect.minY + height + 24 }
}

private struct Drop: View {
    struct Compact: Equatable {
        let others: Int
        let isCopied: Bool
    }

    /// Un arrondi régulier : le liseré, tracé à l'intérieur, le suit exactement.
    static let shape = Capsule(style: .circular)

    let model: IslandModel
    let notice: CodeNotice
    /// `nil` : la grande goutte.
    let compact: Compact?
    let hasRing: Bool
    let isLatest: Bool
    let mark: Island.Mark?
    let size: CGSize
    let style: IslandStyle
    let copy: () -> Void

    var body: some View {
        let isSmall = compact != nil, icon: CGFloat = isSmall ? 20 : 28
        ZStack(alignment: .topLeading) {
            if !isSmall {
                Color.clear.contentShape(Drop.shape).onTapGesture { if mark == nil { copy() } }.accessibilityHidden(true)
                if hasRing {
                    Ring(notice: notice, beats: mark == nil, icon: icon, logos: model.logos, settings: model.settings)
                        .place(CGRect(x: 9, y: 9, width: 42, height: 42))
                        .transition(.fade(in: 0.2, after: 0.1, out: 0.1))
                }
                Sender(notice: notice, hasRing: hasRing).place(CGRect(x: 60, y: 9, width: 148, height: 16), .leading).transition(.fade(in: 0.2, out: 0.08))
                CopyButton(notice: notice, isLatest: isLatest, isConfirmed: mark?.isConfirmed == true, height: 28, style: style, action: copy)
                    .place(CGRect(x: size.width - 16 - 100, y: 16, width: 100, height: 28), .trailing)
                    .transition(.fade(in: 0.2, out: 0.08))
            }
            SenderIcon(notice: notice, size: icon, messagesRadius: isSmall ? 5 : 14, hasBadge: !isSmall, logos: model.logos, settings: model.settings)
                .place(CGRect(x: isSmall ? 8 : 16, y: isSmall ? 8 : 16, width: icon, height: icon))
            let width: CGFloat = isSmall ? 110 : 146
            Text(notice.code.display).codeFont(size: isSmall ? 14 : 24, weight: isSmall ? .semibold : .bold).foregroundStyle(style == .dark ? Color.white : .primary)
                .accessibilityLabel(notice.code.spelled)
                .place(CGRect(x: isSmall ? size.width - 14 - (compact?.others ?? 0 > 0 ? Metric.count : 0) - width : 60, y: isSmall ? 0 : 26, width: width, height: isSmall ? size.height : 28),
                       isSmall ? .trailing : .leading)
            if let compact {
                SmallSender(notice: notice, isCopied: compact.isCopied, style: style)
                    .place(CGRect(x: 36, y: 0, width: 84, height: size.height), .leading)
                    .transition(.fade(in: 0.2, after: 0.24, out: 0.08))
                if compact.others > 0 {
                    Text("+\(compact.others)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.quiet)
                        .accessibilityLabel(compact.others == 1 ? "et un autre code" : "et \(compact.others) autres codes")
                        .place(CGRect(x: size.width - 14 - 30, y: 0, width: 30, height: size.height), .trailing)
                        .transition(.fade(in: 0.2, after: 0.24, out: 0.08))
                }
            }
            if let mark {
                Outline(duration: 0.6, bounds: CGRect(origin: .zero, size: size)) { Drop.shape.inset(by: 1.25).stroke(Palette.green(style), lineWidth: 2.5) }
                    .id(mark.id)
                    .transition(.fade(in: 0, out: 0.08))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .modifier(DropSurface(style: style))
        // La goutte se déplace d'un bloc, bouton compris.
        .geometryGroup()
    }
}

private struct DropSurface: ViewModifier {
    let style: IslandStyle

    @ViewBuilder func body(content: Content) -> some View {
        if style == .glass {
            content.background { GlassEdge() }.clipShape(Drop.shape).glassEffect(.regular, in: Drop.shape)
        } else {
            content.clipShape(Drop.shape)
                .background { Drop.shape.fill(.black).shadow(color: .black.opacity(0.32), radius: 14, y: 8) }
                .environment(\.colorScheme, .dark)
        }
    }
}

/// Le bord lumineux du verre, vif en haut à gauche et en bas à droite : macOS ne dessine ici qu'un trait sombre.
private struct GlassEdge: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Drop.shape.strokeBorder(
            LinearGradient(stops: [
                .init(color: .white, location: 0),
                .init(color: .white.opacity(0.35), location: 0.3),
                .init(color: .white.opacity(0.12), location: 0.55),
                .init(color: .white.opacity(0.45), location: 0.78),
                .init(color: .white, location: 1),
            ], startPoint: UnitPoint(x: 0.41, y: -0.75), endPoint: UnitPoint(x: 0.59, y: 1.75)),
            lineWidth: 1.25
        )
        .opacity(colorScheme == .dark ? 0.75 : 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Le temps qui reste : l'anneau se vide, et bat de plus en plus vite. Sans durée annoncée, pas d'anneau.
private struct Ring: View {
    let notice: CodeNotice
    let beats: Bool
    /// Le côté du logo entouré.
    let icon: CGFloat
    @ObservedObject var logos: LogoStore
    @ObservedObject var settings: Settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var hasBadge: Bool { notice.source == .gmail && logos.logo(for: notice, settings: settings) == nil }

    private struct Beat {
        var scale = 1.0
        var halo = 1.0
        var haloOpacity = 0.0
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let share = notice.remainingShare(at: context.date)
            let period = notice.pulsePeriod(at: context.date), tint = notice.isAlmostOver(at: context.date) ? Palette.ringEnd : Palette.ring
            ZStack {
                if notice.hasKnownExpiry {
                    Circle().stroke(Palette.ringTrack, lineWidth: 3)
                    if beats, !reduceMotion {
                        // Une autre identité quand le rythme change : l'animation repart avec la bonne durée.
                        arc(share, 3, tint).keyframeAnimator(initialValue: Beat(), repeating: true) { view, beat in
                            view.scaleEffect(beat.scale)
                                .background { arc(share, 4, tint).scaleEffect(beat.halo).opacity(beat.haloOpacity) }
                        } keyframes: { _ in
                            KeyframeTrack(\.scale) {
                                CubicKeyframe(1.09, duration: period * 0.14)
                                CubicKeyframe(1, duration: period * 0.31)
                                LinearKeyframe(1, duration: period * 0.55)
                            }
                            KeyframeTrack(\.halo) {
                                LinearKeyframe(1, duration: period * 0.08)
                                CubicKeyframe(1.26, duration: period * 0.62)
                                MoveKeyframe(1)
                                LinearKeyframe(1, duration: period * 0.3)
                            }
                            KeyframeTrack(\.haloOpacity) {
                                MoveKeyframe(0.95)
                                LinearKeyframe(0.95, duration: period * 0.08)
                                LinearKeyframe(0, duration: period * 0.62)
                                LinearKeyframe(0, duration: period * 0.3)
                            }
                        }
                        .id(period)
                    } else {
                        arc(share, 3, tint)
                    }
                }
            }
            .padding(1.5)
        }
        .mask { BadgeGap(icon: hasBadge ? icon : nil).fill(style: FillStyle(eoFill: true)) }
        .accessibilityHidden(true)
    }

    private func arc(_ share: Double, _ width: CGFloat, _ tint: Color) -> some View {
        Circle().trim(from: 0, to: share).stroke(tint, style: StrokeStyle(lineWidth: width, lineCap: .round)).rotationEffect(.degrees(-90))
    }
}

// MARK: - Éléments communs

/// Le liseré avance de gauche à droite, comme une barre de chargement.
private struct Outline<Line: View>: View {
    let duration: Double
    let bounds: CGRect
    @ViewBuilder let line: Line
    @State private var progress = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        line
            .mask(alignment: .topLeading) {
                Rectangle().frame(width: bounds.width * progress, height: bounds.height + 4).offset(x: bounds.minX, y: bounds.minY - 2)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                if reduceMotion { progress = 1 } else { withAnimation(.timingCurve(0.45, 0.05, 0.35, 1, duration: duration)) { progress = 1 } }
            }
    }
}

/// « Banque Lumen · 10 min ». Un nom trop long garde toute la place si l'anneau montre déjà le temps ; sinon, il est raccourci.
private struct Sender: View {
    let notice: CodeNotice
    let hasRing: Bool

    var body: some View {
        Group {
            if notice.hasKnownExpiry {
                TimelineView(.periodic(from: .now, by: 5)) { context in
                    let time = " · \(notice.minutesLeft(at: context.date)) min"
                    if hasRing {
                        ViewThatFits(in: .horizontal) {
                            Text(notice.sender + time)
                            Text(notice.sender)
                        }
                    } else {
                        HStack(spacing: 0) {
                            Text(notice.sender)
                            Text(time).fixedSize()
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            } else {
                Text(notice.sender)
            }
        }
        .font(.system(size: 13, weight: .medium).monospacedDigit()).lineLimit(1).foregroundStyle(Palette.quiet)
    }
}

/// En petit : l'expéditeur, et le temps qui reste en dessous si le message l'annonce.
private struct SmallSender: View {
    let notice: CodeNotice
    let isCopied: Bool
    let style: IslandStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(notice.sender).font(.system(size: 11, weight: .semibold)).lineLimit(1).foregroundStyle(style == .dark ? Color.white : .primary)
                if !notice.hasKnownExpiry { check }
            }
            .frame(height: 13)
            if notice.hasKnownExpiry {
                HStack(spacing: 4) {
                    TimelineView(.periodic(from: .now, by: 1)) { Text(notice.countdown(at: $0.date)) }
                        .font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(Palette.quiet)
                    check
                }
                .frame(height: 13)
            }
        }
    }

    @ViewBuilder private var check: some View {
        if isCopied {
            Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.green(style)).accessibilityLabel("Copié")
        }
    }
}

private struct CopyButton: View {
    let notice: CodeNotice
    let isLatest: Bool
    let isConfirmed: Bool
    let height: CGFloat
    let style: IslandStyle
    let action: () -> Void

    var body: some View {
        // La ZStack isole le fondu du libellé : sinon, il remplace l'arrivée et le départ choisis pour le bouton entier.
        ZStack {
            Button(action: action) {
                if isConfirmed { CopiedLabel().transition(.opacity) } else { Text("Copier").transition(.opacity) }
            }
            .buttonStyle(IslandButton(kind: isConfirmed ? .done : isLatest ? .main : .secondary, height: height, style: style))
            .allowsHitTesting(!isConfirmed)
            .accessibilityLabel(isConfirmed ? "Code copié" : "Copier le code de \(notice.sender)")
        }
    }
}

private struct AlertRow: View {
    let source: NoticeSource
    let style: IslandStyle
    let repair: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            SourceIcon(source: source, size: 36).overlay(alignment: .bottomTrailing) {
                Image(systemName: "exclamationmark.circle.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(.black, .orange).offset(x: 4, y: 4)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(source == .gmail ? "Gmail ne répond plus" : "Messages est illisible").fontWeight(.semibold)
                Text(source == .gmail ? "Autorise-le de nouveau." : "L’accès a été retiré.").foregroundStyle(Palette.quiet)
            }
            .font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Button(source == .gmail ? "Reconnecter" : "Autoriser", action: repair).buttonStyle(IslandButton(kind: .main, height: 32, style: style))
        }
    }
}

/// La coche se trace, comme dans les confirmations de macOS.
private struct CopiedLabel: View {
    @State private var isHidden = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                .symbolEffect(.drawOn, isActive: isHidden && !reduceMotion)
            Text("Copié")
        }
        .onAppear { isHidden = false }
    }
}

private struct IslandButton: ButtonStyle {
    enum Kind { case main, secondary, done }
    let kind: Kind
    let height: CGFloat
    let style: IslandStyle

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold)).lineLimit(1).fixedSize()
            .foregroundStyle(ink)
            .padding(.horizontal, height > 28 ? 14 : kind == .done ? 9 : 12)
            .frame(height: height)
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

private enum Palette {
    /// « .secondary » se lit mal sur le verre sombre.
    static let quiet = Color.primary.opacity(0.68)
    /// Le même anneau pour tous les expéditeurs : bleu sur le verre clair, blanc sur le verre sombre et sur le noir.
    static let ring = adaptive(light: NSColor(red: 0, green: 0.31, blue: 0.7, alpha: 1), dark: .white)
    /// La partie écoulée. Une couleur fixe : sur le verre, « .primary » perd sa transparence sous le détourage de la pastille.
    static let ringTrack = adaptive(light: NSColor(white: 0, alpha: 0.18), dark: NSColor(white: 1, alpha: 0.18))
    /// À la fin du temps annoncé.
    static let ringEnd = adaptive(light: NSColor(red: 0.56, green: 0.21, blue: 0, alpha: 1), dark: NSColor(red: 1, green: 0.7, blue: 0.25, alpha: 1))
    private static let bright = NSColor(red: 0.19, green: 0.82, blue: 0.35, alpha: 1)

    static func green(_ style: IslandStyle) -> Color {
        guard style == .glass else { return Color(nsColor: bright) }
        // Sur le verre clair, le vert de macOS est trop pâle pour du petit texte.
        return adaptive(light: NSColor(red: 0.04, green: 0.42, blue: 0.17, alpha: 1), dark: bright)
    }

    private static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light })
    }
}

/// Anime la taille du texte : macOS passerait sinon d'une taille à l'autre d'un coup.
private struct CodeFont: ViewModifier, Animatable {
    var size: CGFloat
    let weight: Font.Weight
    var animatableData: CGFloat {
        get { size }
        set { size = newValue }
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
    }
}

/// Anime la place comme la forme de l'encoche, image par image : sinon, l'icône prend du retard sur le bord.
private struct Place: ViewModifier, Animatable {
    var rect: CGRect
    let alignment: Alignment
    var animatableData: CGRect.AnimatableData {
        get { rect.animatableData }
        set { rect.animatableData = newValue }
    }

    func body(content: Content) -> some View {
        content.frame(width: max(0, rect.width), height: max(0, rect.height), alignment: alignment).offset(x: rect.minX, y: rect.minY)
    }
}

/// Un élément secondaire : net à sa place, flou et un peu plus petit en arrivant et en partant.
private struct Focus: ViewModifier {
    let rect: CGRect
    let isSharp: Bool

    func body(content: Content) -> some View {
        content.scaleEffect(isSharp ? 1 : 0.92, anchor: rect.anchor(.center)).blur(radius: isSharp ? 0 : 6).opacity(isSharp ? 1 : 0)
    }
}

/// Le trajet entre l'encoche et la place d'un élément.
private struct Travel: ViewModifier {
    let rect: CGRect
    let anchor: UnitPoint
    let scale: CGFloat
    let offset: CGSize

    func body(content: Content) -> some View {
        content.scaleEffect(scale, anchor: rect.anchor(anchor)).offset(offset)
    }
}

/// Quand un élément secondaire arrive et repart, en secondes.
private struct FocusTime {
    let duration: Double, delay: Double, out: Double

    init(in duration: Double, after delay: Double, out: Double) { (self.duration, self.delay, self.out) = (duration, delay, out) }

    /// Après le passage du code, qui traverse leur place.
    static let detail = FocusTime(in: 0.16, after: 0.12, out: 0.1)
}

private extension CGRect {
    /// `place` décale le dessin sans déplacer son cadre, resté en haut à gauche : le point d'appui doit suivre le dessin.
    func anchor(_ point: UnitPoint) -> UnitPoint {
        UnitPoint(x: point.x + minX / max(1, width), y: point.y + minY / max(1, height))
    }
}

private extension View {
    func place(_ rect: CGRect, _ alignment: Alignment, _ time: FocusTime) -> some View {
        place(rect, alignment).transition(.focus(rect, time))
    }

    func codeFont(size: CGFloat, weight: Font.Weight) -> some View { modifier(CodeFont(size: size, weight: weight)) }

    /// À une place fixe, comptée depuis le coin haut gauche.
    func place(_ rect: CGRect, _ alignment: Alignment = .center) -> some View {
        modifier(Place(rect: rect, alignment: alignment))
    }
}

private extension AnyTransition {
    /// Une goutte descend du haut de l'écran et y remonte.
    static func drop(insertion: AnyTransition? = nil, distance: CGFloat) -> AnyTransition {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return .identity }
        let above = AnyTransition.offset(y: -distance)
        return .asymmetric(insertion: insertion ?? above.animation(.open), removal: above.animation(.close))
    }

    /// Une goutte sous une autre. Copiée, elle remonte derrière ; sinon, elle s'efface quand les gouttes se réduisent.
    static func lowerDrop(isCopied: Bool) -> AnyTransition {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return .identity }
        let behind = AnyTransition.offset(y: -Metric.drop.height - Metric.dropSpacing).animation(.close).combined(with: .opacity.animation(.linear(duration: 0.2)))
        let short = AnyTransition.offset(y: -12).combined(with: .opacity).animation(.linear(duration: 0.12))
        return .asymmetric(insertion: .fade(in: 0.2, out: 0), removal: isCopied ? behind : short)
    }

    static func slide(x: CGFloat) -> AnyTransition { .offset(x: x).animation(.close) }

    static func focus(_ rect: CGRect, _ time: FocusTime) -> AnyTransition {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return .identity }
        let blurred = AnyTransition.modifier(active: Focus(rect: rect, isSharp: false), identity: Focus(rect: rect, isSharp: true))
        return .asymmetric(insertion: blurred.animation(.linear(duration: time.duration).delay(time.delay)), removal: blurred.animation(.linear(duration: time.out)))
    }

    /// `leaving` : un autre départ qu'un fondu.
    static func fade(in duration: Double, after delay: Double = 0, leaving: AnyTransition? = nil, out: Double) -> AnyTransition {
        // Sinon, l'ancien contenu s'efface par-dessus un dessin déjà changé.
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return .identity }
        return .asymmetric(insertion: .opacity.animation(.linear(duration: duration).delay(delay)), removal: leaving ?? .opacity.animation(.linear(duration: out)))
    }
}

private extension Island.Phase {
    /// Les codes ouverts.
    var rows: Int { if case .expanded(let notices, _) = self { notices.count } else { 0 } }

    func mark(on notice: CodeNotice) -> Island.Mark? {
        if case .expanded(_, let mark?) = self, mark.id == notice.id { return mark }
        return nil
    }
}

private extension DetectedCode {
    /// VoiceOver lirait sinon « quatre cent quatre-vingt-deux mille ».
    var spelled: String { value.map(String.init).joined(separator: " ") }
}
