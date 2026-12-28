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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isAttached = layout.isAttached(style)
        let phase = model.island.phase(isAttached: isAttached), frame = layout.frame(phase, style)
        let rect = CGRect(x: frame.minX - window.minX, y: window.maxY - frame.maxY, width: frame.width, height: frame.height)
        ZStack(alignment: .topLeading) {
            if isAttached {
                NotchIsland(model: model, phase: phase, copied: model.island.copiedAlone, rect: rect, notchHeight: layout.notch?.height ?? 0)
            } else {
                Drops(model: model, phase: phase, copied: model.island.copiedAlone, rect: rect, style: style)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(reduceMotion ? nil : motion(phase), value: phase)
        .ignoresSafeArea()
    }

    /// Un léger rebond en s'ouvrant, aucun en se repliant.
    private func motion(_ phase: Island.Phase) -> Animation {
        switch phase {
        case .expanded, .alert: .spring(duration: 0.42, bounce: 0.16)
        default: .spring(duration: 0.4, bounce: 0)
        }
    }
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
    let notchHeight: CGFloat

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

    var body: some View {
        let ear: CGFloat = isOpen ? 10 : 6, radius: CGFloat = isOpen ? 26 : 12
        let shape = NotchShape(rect: rect, ear: ear, radius: radius)
        ZStack(alignment: .topLeading) {
            if let title {
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.quiet)
                    .place(CGRect(x: rect.minX + Metric.margin, y: 0, width: Metric.header - Metric.margin, height: notchHeight), .leading)
                    .transition(.fade(in: 0.2, out: 0.08))
            }
            if case .expanded(let notices, _) = phase {
                ForEach(1..<max(1, notices.count), id: \.self) { index in
                    Capsule().fill(.white.opacity(0.2))
                        .place(CGRect(x: rect.minX + Metric.margin + textInset, y: rowTop(index) - Metric.spacing / 2 - 1, width: rect.width - 2 * Metric.margin - textInset, height: 2))
                        .transition(.fade(in: 0.2, out: 0.08))
                }
            }
            ForEach(cards, id: \.notice.id) { card($0.notice, $0.place) }
            if case .compact(let notices, let isCopied) = phase, let notice = notices.first {
                SmallSender(notice: notice, isCopied: isCopied, style: .dark)
                    .place(CGRect(x: rect.minX + 40, y: 0, width: 84, height: rect.height), .leading)
                    .transition(.fade(in: 0.24, after: 0.28, out: 0.08))
            }
            if case .alert(let source) = phase {
                AlertRow(source: source, style: .dark) { model.repair(source) }
                    .place(CGRect(x: rect.minX + Metric.margin, y: rowTop(0), width: rect.width - 2 * Metric.margin, height: Metric.row))
                    .transition(.fade(in: 0.2, out: 0.08))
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
        notchHeight + Metric.underNotch + CGFloat(index) * (Metric.row + Metric.spacing)
    }

    /// Chaque élément garde son identité d'une phase à l'autre : il glisse vers sa nouvelle place.
    @ViewBuilder private func card(_ notice: CodeNotice, _ place: Place) -> some View {
        let row = place.row
        let top = rowTop(row ?? 0), left = rect.minX + (row == nil ? 12 : Metric.margin), right = rect.maxX - (row == nil ? 12 : Metric.margin)
        let mark = phase.mark(on: notice)
        ZStack(alignment: .topLeading) {
            if row != nil {
                Color.clear.contentShape(Rectangle()).onTapGesture { if mark == nil { model.copy(notice.id, staysOpen: false) } }
                    .place(CGRect(x: left, y: top, width: right - left, height: Metric.row))
                    .accessibilityHidden(true)
                if !copied.contains(notice.id) {
                    Ring(notice: notice, beats: mark == nil, icon: 36, logos: model.logos, settings: model.settings)
                        .place(CGRect(x: left, y: top - 2, width: 48, height: 48))
                        .transition(.fade(in: 0.2, after: 0.1, out: 0.1))
                }
                Sender(notice: notice, hasRing: !copied.contains(notice.id))
                    .place(CGRect(x: left + textInset, y: top, width: right - left - textInset - 90, height: 16), .leading)
                    .transition(.fade(in: 0.2, out: 0.08))
                CopyButton(notice: notice, isLatest: row == 0, isConfirmed: mark?.isConfirmed == true, height: 32, style: .dark) { model.copy(notice.id, staysOpen: false) }
                    .place(CGRect(x: right - 110, y: top + 6, width: 110, height: 32), .trailing)
                    .transition(.fade(in: 0.2, out: 0.12))
            }
            let icon: CGFloat = row == nil ? 20 : 36
            SenderIcon(notice: notice, size: icon, messagesRadius: row == nil ? 5 : 18, hasBadge: row != nil, logos: model.logos, settings: model.settings)
                .place(CGRect(x: row == nil ? left : left + 6, y: row == nil ? (rect.height - icon) / 2 : top + 4, width: icon, height: icon))
            if place != .checked {
                let width: CGFloat = row == nil ? 110 : right - left - textInset - 90
                let isTrailing = place == .compact
                Text(notice.code.display).codeFont(size: row == nil ? 14 : 26, weight: row == nil ? .semibold : .bold).foregroundStyle(.white)
                    .accessibilityLabel(notice.code.spelled)
                    .place(CGRect(x: isTrailing ? right - width : left + (row == nil ? 28 : textInset), y: row == nil ? 0 : top + 16, width: width, height: row == nil ? rect.height : 28),
                           isTrailing ? .trailing : .leading)
                    .transition(.fade(in: 0.2, out: 0.06))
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
                .transition(.fade(in: 0.16, after: 0.1, out: 0.12))
            }
        }
        // En petit, un code n'apparaît qu'après un autre : sur place, quand l'encoche s'est élargie.
        .transition(row == nil ? .fade(in: 0.24, after: 0.3, out: 0.14) : .fade(in: 0.2, out: 0.1))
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

    var body: some View {
        // Un élément supprimé garde sa place pendant qu'il s'efface.
        ZStack(alignment: .topLeading) {
            ForEach(Array(notices.enumerated()), id: \.element.id) { index, notice in
                if case .compact(let all, let isCopied) = phase {
                    Drop(model: model, notice: notice, compact: .init(others: all.count - 1, isCopied: isCopied), hasRing: false, isLatest: true, mark: nil, size: rect.size, style: style) {}
                        .offset(x: rect.minX, y: rect.minY)
                } else {
                    let mark = phase.mark(on: notice)
                    Drop(model: model, notice: notice, compact: nil, hasRing: !copied.contains(notice.id), isLatest: index == 0, mark: mark, size: Metric.drop, style: style) { model.copy(notice.id, staysOpen: true) }
                        .offset(x: rect.minX, y: rect.minY + CGFloat(index) * (Metric.drop.height + Metric.dropSpacing))
                }
            }
            .transition(.drop)
            if case .alert(let source) = phase {
                AlertRow(source: source, style: style) { model.repair(source) }
                    .padding(.leading, 12).padding(.trailing, 16)
                    .frame(width: rect.width, height: rect.height)
                    .modifier(DropSurface(style: style))
                    .offset(x: rect.minX, y: rect.minY)
                    .transition(.fade(in: 0.2, out: 0.12))
            }
        }
    }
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
            content.clipShape(Drop.shape).glassEffect(.regular, in: Drop.shape)
        } else {
            content.clipShape(Drop.shape)
                .background { Drop.shape.fill(.black).shadow(color: .black.opacity(0.32), radius: 14, y: 8) }
                .environment(\.colorScheme, .dark)
        }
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
                    Circle().stroke(.primary.opacity(0.18), lineWidth: 3)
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
        Button(action: action) {
            if isConfirmed { CopiedLabel().transition(.opacity) } else { Text("Copier").transition(.opacity) }
        }
        .buttonStyle(IslandButton(kind: isConfirmed ? .done : isLatest ? .main : .secondary, height: height, style: style))
        .allowsHitTesting(!isConfirmed)
        .accessibilityLabel(isConfirmed ? "Code copié" : "Copier le code de \(notice.sender)")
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

private extension View {
    func codeFont(size: CGFloat, weight: Font.Weight) -> some View { modifier(CodeFont(size: size, weight: weight)) }

    /// À une place fixe, comptée depuis le coin haut gauche.
    func place(_ rect: CGRect, _ alignment: Alignment = .center) -> some View {
        modifier(Place(rect: rect, alignment: alignment))
    }
}

private extension AnyTransition {
    /// Une goutte copiée s'en va vers le haut.
    static var drop: AnyTransition {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return .identity }
        return .asymmetric(insertion: .fade(in: 0.2, out: 0), removal: .offset(y: -12).combined(with: .opacity).animation(.linear(duration: 0.12)))
    }

    static func fade(in duration: Double, after delay: Double = 0, out: Double) -> AnyTransition {
        // Sinon, l'ancien contenu s'efface par-dessus un dessin déjà changé.
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return .identity }
        return .asymmetric(insertion: .opacity.animation(.linear(duration: duration).delay(delay)), removal: .opacity.animation(.linear(duration: out)))
    }
}

private extension Island.Phase {
    func mark(on notice: CodeNotice) -> Island.Mark? {
        if case .expanded(_, let mark?) = self, mark.id == notice.id { return mark }
        return nil
    }
}

private extension DetectedCode {
    /// VoiceOver lirait sinon « quatre cent quatre-vingt-deux mille ».
    var spelled: String { value.map(String.init).joined(separator: " ") }
}
