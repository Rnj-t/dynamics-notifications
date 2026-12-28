import AppKit
import SwiftUI

/// Désinstalle l'app, après confirmation. Un script prend le relais, car l'app doit être fermée avant d'aller à la corbeille.
@MainActor
final class Uninstaller {
    private let sources: Sources
    private let connection: ConnectionModel
    private var window: CardWindow?

    init(sources: Sources, connection: ConnectionModel) { (self.sources, self.connection) = (sources, connection) }

    func ask() {
        if window == nil {
            window = CardWindow(title: "Désinstaller", UninstallView(cancel: { [weak self] in self?.window?.close() }, uninstall: { [weak self] in self?.run(keeping: $0) }))
        }
        window?.show()
    }

    private func run(keeping: Bool) {
        guard !Demo.isOn else { return }
        let app = Bundle.main.bundleURL, files = FileManager.default
        guard files.isWritableFile(atPath: app.path), files.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            return explain("L’app ne peut pas se désinstaller d’ici", "Rien n’a changé. Ouvre-la depuis le dossier Applications, avec un compte administrateur.")
        }
        do {
            // D'abord : un accès à Gmail ne doit pas rester sans l'app.
            try sources.forgetGmail()
        } catch {
            return explain("L’app n’a pas été désinstallée", "L’accès à Gmail n’a pas pu être effacé du trousseau. Tes réglages sont intacts. Ouvre ta session, puis réessaie.")
        }
        do {
            try Script.run("desinstaller", [keeping ? "garder" : "tout"])
        } catch {
            return explain("L’app n’a pas été désinstallée", "\(error.localizedDescription)\n\nTes réglages sont intacts, mais Gmail est à reconnecter.")
        }
        connection.forget()
        NSApp.terminate(nil)
    }

    private func explain(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate()
        alert.runModal()
    }
}

private struct UninstallView: View {
    let cancel: () -> Void
    let uninstall: (Bool) -> Void
    @State private var keeps = !Arguments.contains("--tout")

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Header(nil, "Désinstaller Dynamic Notifications ?", "L’app se ferme et va dans la corbeille.")
            Card {
                Toggle(isOn: $keeps) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Garder mes réglages")
                        Text("Pour les retrouver si tu réinstalles l’app.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.leading, 4)
                }
                .toggleStyle(.checkbox).padding(.vertical, 9)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Sera retiré de ce Mac").fontWeight(.semibold)
                ForEach(removed, id: \.self) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").accessibilityHidden(true)
                        Text(line)
                    }
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 2)
            Footer {
                Button("Annuler", action: cancel).keyboardShortcut(.cancelAction)
                // Pas de touche Entrée sur un effacement.
                Button(keeps ? "Désinstaller" : "Tout supprimer") { uninstall(keeps) }.main().tint(.red)
            }
        }
        .cardWindowLayout()
    }

    private var removed: [String] {
        ["L’accès à Gmail, ta clé Google et l’accès à Messages", "Les logos, les fichiers temporaires et le journal"] + (keeps ? [] : ["Tes réglages, définitivement"])
    }
}
