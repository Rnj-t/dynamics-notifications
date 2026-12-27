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
}

/// Qui envoie le code : son logo, sinon son initiale avec une pastille Gmail. Un SMS garde l'icône de Messages.
struct SenderIcon: View {
    let notice: CodeNotice
    let size: CGFloat
    /// L'arrondi de l'icône de Messages, si ce n'est pas le sien.
    var messagesRadius: CGFloat?
    /// En petit, la pastille serait illisible.
    var hasBadge = true
    @ObservedObject var logos: LogoStore
    @ObservedObject var settings: Settings

    private var logo: NSImage? { settings.showsLogos ? notice.senderDomain.flatMap { logos.images[$0] } : nil }

    var body: some View {
        if notice.source == .messages {
            if let messagesRadius {
                SourceIcon(source: .messages, size: size).clipShape(.rect(cornerRadius: messagesRadius, style: .continuous))
            } else {
                SourceIcon(source: .messages, size: size)
            }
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
                        .overlay(alignment: .bottomTrailing) {
                            if hasBadge { SourceIcon(source: .gmail, size: (size * 0.36 + 2.5).rounded()).offset(x: 3, y: 3) }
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
