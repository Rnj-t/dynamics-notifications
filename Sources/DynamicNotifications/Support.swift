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

/// Les mises à jour et la désinstallation seulement : jamais de code, de message ni d'expéditeur.
enum Log {
    private static let url = URL.libraryDirectory.appending(path: "Logs/Dynamic Notifications.log")

    static func write(_ line: String) {
        let data = Data("\(Date().formatted(.iso8601)) \(line)\n".utf8)
        guard let handle = try? FileHandle(forWritingTo: url) else {
            try? data.write(to: url)
            return
        }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
    }
}

/// Un script de l'app qui prend le relais une fois l'app fermée.
enum Script {
    /// Le script reçoit le numéro de processus de l'app, son chemin, puis `arguments`.
    static func run(_ name: String, _ arguments: [String]) throws {
        guard let script = Bundle.main.url(forResource: name, withExtension: "sh") else { throw CocoaError(.fileNoSuchFile) }
        // Lu dans l'app signée et transmis à bash : aucune copie sur le disque, et l'app peut être déplacée entre-temps.
        let content = try String(contentsOf: script, encoding: .utf8)
        let process = Process()
        process.executableURL = URL(filePath: "/bin/bash")
        process.arguments = ["-c", content, name + ".sh", String(getpid()), Bundle.main.bundlePath] + arguments
        // Des variables d'environnement peuvent changer ce que bash exécute : ne transmettre que le nécessaire.
        let kept = ["USER", "LOGNAME", "TMPDIR", "__CF_USER_TEXT_ENCODING"]
        process.environment = ProcessInfo.processInfo.environment.filter { kept.contains($0.key) }
            .merging(["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]) { $1 }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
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
