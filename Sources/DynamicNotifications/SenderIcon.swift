import AppKit
import Connexions
import Noyau
import SwiftUI

/// Les logos des expéditeurs. Cherchés à l'arrivée d'un code seulement, puis gardés sur le disque pour les suivants.
@MainActor
final class LogoStore: ObservableObject {
    @Published private(set) var images: [String: NSImage] = [:]
    /// Déjà lus ou cherchés, avec ou sans résultat.
    private var records: [String: LogoRecord] = [:]
    private var searches: [String: Task<Void, Never>] = [:]
    private let finder = LogoFinder()
    /// macOS exclut ce dossier des sauvegardes, et la désinstallation le supprime. Rien pour la démonstration.
    private let shelf = Demo.isOn ? nil : LogoShelf(folder: .cachesDirectory.appending(path: "app.dynamicnotifications/logos"))

    /// Un logo connu est prêt au retour. Sinon, la recherche continue en arrière-plan.
    func load(_ domain: String) {
        if records[domain] == nil, let record = shelf?.read(domain) { keep(record, for: domain) }
        guard records[domain]?.isStale(at: Date()) ?? true, searches[domain] == nil else { return }
        searches[domain] = Task {
            do {
                let record = LogoRecord(logo: try await finder.find(domain), checkedAt: Date())
                // Désactivés entre-temps : ne rien garder.
                guard !Task.isCancelled else { return }
                keep(record, for: domain)
                try? shelf?.write(record, for: domain)
            } catch {
                // Une panne de réseau : l'ancien logo reste, et le prochain code réessaiera.
                guard !Task.isCancelled else { return }
            }
            searches[domain] = nil
        }
    }

    func show(_ data: Data, origin: Logo.Origin = .brand, for domain: String) {
        keep(LogoRecord(logo: Logo(data: data, origin: origin), checkedAt: Date()), for: domain)
    }

    /// Efface tout, du disque aussi.
    func forget() {
        searches.values.forEach { $0.cancel() }
        (searches, records, images) = ([:], [:], [:])
        try? shelf?.erase()
    }

    private func keep(_ record: LogoRecord, for domain: String) {
        records[domain] = record
        images[domain] = record.logo.flatMap(Self.image)
    }

    private static func image(_ logo: Logo) -> NSImage? {
        guard let image = NSImage(data: logo.data), image.isValid, image.size.width > 0, image.size.height > 0 else { return nil }
        // Un logo de mail est fait pour un rond. L'icône d'un site, pas toujours.
        return logo.origin == .brand ? image : fitted(image)
    }

    /// L'icône sur un carré blanc, avec une marge si le rond devait la couper.
    private static func fitted(_ image: NSImage) -> NSImage? {
        let side = 96
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: side * 4, bitsPerPixel: 32),
              let context = NSGraphicsContext(bitmapImageRep: bitmap), let bytes = bitmap.bitmapData else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: place(image.size, side: CGFloat(side)))
        context.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        guard let scale = SiteIcon.scale(pixels: Array(UnsafeBufferPointer(start: bytes, count: side * side * 4)), side: side) else { return nil }
        return NSImage(size: NSSize(width: side, height: side), flipped: false) { square in
            NSColor.white.setFill()
            square.fill()
            NSGraphicsContext.current?.imageInterpolation = .high
            image.draw(in: place(image.size, side: square.width, scale: scale))
            return true
        }
    }

    /// Entière et centrée.
    private nonisolated static func place(_ size: NSSize, side: CGFloat, scale: CGFloat = 1) -> NSRect {
        let ratio = side * scale / max(size.width, size.height), width = size.width * ratio, height = size.height * ratio
        return NSRect(x: (side - width) / 2, y: (side - height) / 2, width: width, height: height)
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
