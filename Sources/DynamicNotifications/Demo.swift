import AppKit
import Noyau
import SwiftUI

/// `--demo` : des codes inventés sur un faux fond, pour les captures. Ni Gmail, ni Messages, ni les vrais réglages ne sont lus.
/// `--etape` choisit ce qui est montré, `--encoche` dessine celle du MacBook Air, `--verre` et `--noir` imposent un style, `--sombre` l'apparence.
@MainActor
enum Demo {
    static let isOn = Arguments.contains("--demo")
    static let hasNotch = isOn && Arguments.contains("--encoche")
    private static var windows: [NSWindow] = []

    static var store: UserDefaults {
        let name = "app.dynamicnotifications.demo"
        UserDefaults().removePersistentDomain(forName: name)
        return UserDefaults(suiteName: name)!
    }

    static func start(model: IslandModel, settings: Settings, showSettings: () -> Void, showConnection: (ConnectionModel.Step) -> Void) {
        if Arguments.contains("--sombre") { NSApp.appearance = NSAppearance(named: .darkAqua) }
        showBackdrop()
        for screen in Screen.all {
            if Arguments.contains("--verre") { settings.display.choices[screen.info.id] = .init(style: .glass) }
            if Arguments.contains("--noir") { settings.display.choices[screen.info.id] = .init(style: .dark) }
        }
        model.isFrozen = true
        let sms = notice("sms", "482913", "Banque Lumen", .messages, minutes: 10, age: 0), mail = notice("mail", "730164", "Atelier Vélo", .gmail, minutes: 4, age: 30)
        switch Arguments.value("--etape") {
        case "mail": model.receive(mail)
        case "deux":
            model.receive(mail)
            model.receive(sms)
        case "auto":
            model.receive(sms)
            model.confirm("sms")
        case "copie":
            model.receive(sms)
            model.copy("sms")
        case "reduit":
            // Arrivé il y a dix secondes : le panneau s'est déjà refermé.
            model.receive(notice("sms", "482913", "Banque Lumen", .messages, minutes: 10, age: 10), now: Date() - 10)
            model.isFrozen = false
            model.refresh()
        case "panne": model.warn(.gmail)
        case "reglages": showSettings()
        case let name? where name == "desinstaller" || updates[name] != nil: break
        case let name? where steps[name] != nil: showConnection(steps[name]!)
        default: model.receive(sms)
        }
    }

    private static let steps: [String: ConnectionModel.Step] = [
        "depart": .start, "gmail-1": .gmailIntro, "gmail-2": .gmailKey, "gmail-main": .gmailManual, "gmail-fichier": .gmailWrongFile(.web), "gmail-3": .gmailReady,
        "gmail-4": .gmailWaiting, "gmail-aide": .gmailHelp, "gmail-refus": .gmailRefused, "gmail-echec": .gmailFailed("Motif : aucune réponse."), "gmail-5": .gmailDone,
        "messages-1": .messagesIntro, "messages-2": .messagesGuide, "messages-vide": .messagesEmpty, "messages-3": .messagesTransfer, "messages-4": .messagesDone,
    ]

    static let news = ["Exemple de nouveauté.", "Une autre, un peu plus longue, pour voir le texte passer à la ligne suivante."]
    static var update: UpdateState? { Arguments.value("--etape").flatMap { updates[$0] } }
    private static let updates: [String: UpdateState] = [
        "maj-repos": .upToDate, "maj-cherche": .searching, "maj-tele": .downloading("1.1 (15)", received: 1_400_000, total: 2_300_000), "maj-prete": .ready("1.1 (15)"),
        "maj-faite": .installed("1.1 (15)"), "maj-echec": .failed(.download, "Vérifie ta connexion, puis réessaie."), "maj-retour": .rolledBack("1.1 (15)"),
    ]

    /// Une clé inventée, lue comme une vraie.
    static func keyFile() -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "client_secret_exemple.json")
        try? Data(#"{"installed":{"client_id":"exemple.apps.googleusercontent.com","client_secret":"exemple"}}"#.utf8).write(to: url)
        return url
    }

    private static func notice(_ id: String, _ code: String, _ sender: String, _ source: NoticeSource, minutes: Int, age: TimeInterval) -> CodeNotice {
        CodeNotice(id: id, code: DetectedCode(value: code, validMinutes: minutes), sender: sender, source: source, receivedAt: Date() - age)
    }

    private static func showBackdrop() {
        guard let screen = NSScreen.main, let path = Arguments.value("--fond"), let image = NSImage(contentsOfFile: path) else { return }
        show(screen.frame, level: .normal) { Image(nsImage: image).resizable().scaledToFill() }
        guard hasNotch else { return }
        // L'encoche réelle cache tout ce qui passe dessous.
        show(CGRect(x: screen.frame.midX - 90, y: screen.frame.maxY - 32, width: 180, height: 32), level: NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)) {
            UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12, style: .continuous).fill(.black)
        }
    }

    private static func show(_ frame: CGRect, level: NSWindow.Level, @ViewBuilder content: () -> some View) {
        let window = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let view = NSHostingView(rootView: content().ignoresSafeArea())
        view.sizingOptions = []
        window.contentView = view
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = level
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.setFrame(frame, display: true)
        window.orderFrontRegardless()
        windows.append(window)
    }
}
