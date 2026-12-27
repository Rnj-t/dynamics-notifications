import AppKit
import Noyau
import SwiftUI

enum Arguments {
    static func contains(_ name: String) -> Bool { CommandLine.arguments.contains(name) }

    static func value(_ name: String) -> String? {
        let arguments = CommandLine.arguments
        return arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    }
}

@MainActor
enum Clipboard {
    /// Marqué confidentiel : les gestionnaires de presse-papiers qui respectent cette marque ne l'enregistrent pas.
    static func copy(_ code: DetectedCode) {
        let board = NSPasteboard.general, concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        board.declareTypes([.string, concealed], owner: nil)
        board.setString("", forType: concealed)
        board.setString(code.value, forType: .string)
    }
}

/// L'icône de l'app d'origine, à la taille demandée.
struct SourceIcon: View {
    let source: NoticeSource
    let size: CGFloat

    /// macOS laisse une marge autour du dessin d'une icône : il occupe 824 points sur 1024.
    private static let bleed: CGFloat = 1024 / 824
    private static let messages = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.MobileSMS")
        .map { NSWorkspace.shared.icon(forFile: $0.path) }
    /// Gmail n'est pas une app du Mac : son icône officielle, propriété de Google, est fournie avec la nôtre.
    private static let gmail = Bundle.main.url(forResource: "Gmail", withExtension: "png").flatMap(NSImage.init(contentsOf:))

    var body: some View {
        Group {
            if source == .messages, let icon = Self.messages {
                Image(nsImage: icon).resizable().frame(width: size * Self.bleed, height: size * Self.bleed)
            } else if source == .gmail, let icon = Self.gmail {
                // L'image est carrée : c'est l'App Store, ou ici l'app, qui l'arrondit.
                Image(nsImage: icon).resizable().interpolation(.high).clipShape(.rect(cornerRadius: size * 0.25, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: size * 0.25, style: .continuous).fill(.white).stroke(.black.opacity(0.12), lineWidth: 0.5)
                    .overlay { Image(systemName: source == .gmail ? "envelope.fill" : "message.fill").font(.system(size: size * 0.46)).foregroundStyle(.red) }
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(source.name)
    }
}

extension NoticeSource {
    var name: String { self == .gmail ? "Gmail" : "Messages" }
}
