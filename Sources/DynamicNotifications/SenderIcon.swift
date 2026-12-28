import AppKit
import Connexions
import Noyau
import SwiftUI

/// Les logos des expéditeurs. En mémoire seulement : le disque ne garde pas la liste de qui écrit.
@MainActor
final class LogoStore: ObservableObject {
    @Published private(set) var images: [String: NSImage] = [:]
    /// Déjà cherchés, avec ou sans résultat.
    private var known: Set<String> = []
    private let finder = LogoFinder()

    func load(_ domain: String) {
        guard known.insert(domain).inserted else { return }
        Task {
            do {
                if let data = try await finder.find(domain) { show(data, for: domain) }
            } catch {
                // Une panne de réseau : le prochain code réessaiera.
                known.remove(domain)
            }
        }
    }

    func show(_ data: Data, for domain: String) {
        guard let image = NSImage(data: data), image.isValid, image.size.width > 0, image.size.height > 0 else { return }
        images[domain] = image
    }

    func logo(for notice: CodeNotice, settings: Settings) -> NSImage? {
        settings.showsLogos ? notice.senderDomain.flatMap { images[$0] } : nil
    }
}

/// La pastille Gmail, en bas à droite de l'initiale. Un vide la détache du logo et de l'anneau, blanc comme elle.
struct BadgeGap: Shape {
    /// Le côté du logo, ou `nil` s'il n'a pas de pastille : rien n'est alors découpé.
    let icon: CGFloat?

    static func badge(on icon: CGFloat) -> CGFloat { (icon * 0.36 + 2.5).rounded() }
    /// De combien la pastille dépasse du logo.
    static let overhang: CGFloat = 3
    private static let gap: CGFloat = 2

    func path(in rect: CGRect) -> Path {
        // Plus large que la vue : le halo de l'anneau en déborde quand il bat.
        var path = Path(rect.insetBy(dx: -20, dy: -20))
        if let icon {
            let badge = Self.badge(on: icon), edge = icon / 2 + Self.overhang
            let hole = CGRect(x: rect.midX + edge - badge, y: rect.midY + edge - badge, width: badge, height: badge).insetBy(dx: -Self.gap, dy: -Self.gap)
            path.addRoundedRect(in: hole, cornerSize: CGSize(width: badge * 0.25 + Self.gap, height: badge * 0.25 + Self.gap), style: .continuous)
        }
        return path
    }
}

/// Qui envoie le code : son logo, sinon son initiale avec une pastille Gmail. Un SMS garde l'icône de Messages.
struct SenderIcon: View {
    let notice: CodeNotice
    let size: CGFloat
    /// L'arrondi de l'icône de Messages : ronde quand un anneau l'entoure.
    let messagesRadius: CGFloat
    /// En petit, la pastille serait illisible.
    var hasBadge = true
    @ObservedObject var logos: LogoStore
    @ObservedObject var settings: Settings

    private var logo: NSImage? { logos.logo(for: notice, settings: settings) }

    var body: some View {
        if notice.source == .messages {
            SourceIcon(source: .messages, size: size).clipShape(.rect(cornerRadius: messagesRadius, style: .continuous))
        } else {
            ZStack {
                if let logo {
                    // Le fond blanc sert aux logos transparents.
                    Image(nsImage: logo).resizable().interpolation(.high).scaledToFill()
                        .frame(width: size, height: size).background(.white).clipShape(Circle())
                        .overlay { Circle().stroke(.black.opacity(0.12), lineWidth: 0.5) }
                        .transition(.opacity)
                } else {
                    Circle().fill(Self.colors[notice.senderColor(among: Self.colors.count)])
                        .overlay { Text(notice.senderInitial).font(.system(size: size * 0.5, weight: .medium)).foregroundStyle(.white) }
                        .mask { BadgeGap(icon: hasBadge ? size : nil).fill(style: FillStyle(eoFill: true)) }
                        .overlay(alignment: .bottomTrailing) {
                            if hasBadge { SourceIcon(source: .gmail, size: BadgeGap.badge(on: size)).offset(x: BadgeGap.overhang, y: BadgeGap.overhang) }
                        }
                        .transition(.opacity)
                }
            }
            .frame(width: size, height: size)
            .animation(.easeOut(duration: 0.2), value: logo)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(NoticeSource.gmail.name)
        }
    }

    /// Assez foncées pour une lettre blanche.
    private static let colors = [0x7C3AED, 0x0F766E, 0xB4235A, 0x1D4ED8, 0xB45309, 0x15803D, 0x0E7490, 0xB91C1C].map { (hex: Int) in
        Color(red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
