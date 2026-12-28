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
        model.logos.show(Data(logo.utf8), for: "atelier-velo.exemple")
        model.logos.show(Data(wideIcon.utf8), origin: .site, for: "marche-azur.exemple")
        model.logos.show(Data(fullIcon.utf8), origin: .site, for: "lumio.exemple")
        let now = Date()
        let sms = notice("sms", "482913", "Banque Lumen", .messages, minutes: 10, age: 10), mail = notice("mail", "730164", "Atelier Vélo", .gmail, domain: "atelier-velo.exemple", minutes: 10, age: 370)
        /// Les codes arrivent, puis `then` amène au moment voulu.
        func freeze(_ notices: CodeNotice..., then: (inout Island) -> Void = { _ in }) {
            var island = Island()
            notices.forEach { island.receive($0, now: now - 10) }
            then(&island)
            model.freeze(island)
        }
        func copied(after seconds: TimeInterval) -> (inout Island) -> Void {
            { island in
                _ = island.copy(id: "sms", staysOpen: !hasNotch, now: now - 5)
                island.advance(to: now - 5 + seconds)
            }
        }
        let compact: (inout Island) -> Void = { $0.advance(to: now) }
        switch Arguments.value("--etape") {
        case "mail": freeze(mail)
        case "deux": freeze(mail, sms)
        case "icones": freeze(notice("plein", "915027", "Lumio", .gmail, domain: "lumio.exemple", minutes: 10, age: 200), notice("large", "268450", "Marché Azur", .gmail, domain: "marche-azur.exemple", minutes: 10, age: 100))
        case "trois": freeze(notice("tri", "XK4E-A5MW", "Assurance Exemple Mutuelle", .gmail, minutes: 5, age: 250), mail, sms)
        case "sans-duree": freeze(notice("sms", "482913", "Banque Lumen", .messages, minutes: nil, age: 10))
        case "auto": freeze(sms) {
            $0.confirm(id: "sms", now: now - 10)
            $0.advance(to: now - 8)
        }
        case "auto-long": freeze(mail, notice("tri", "XK4E-A5MW", "Assurance Exemple Mutuelle", .gmail, minutes: 5, age: 250)) {
            $0.confirm(id: "tri", now: now - 10)
            $0.advance(to: now - 8)
        }
        case "copie": freeze(mail, sms, then: copied(after: 0.7))
        case "retour": freeze(mail, sms, then: copied(after: 1.4))
        case "coche": freeze(mail, sms, then: copied(after: 2.1))
        case "reduit-mail": freeze(mail, then: compact)
        case "initiale": freeze(notice("tri", "XK4E-A5MW", "Assurance Exemple Mutuelle", .gmail, minutes: 5, age: 250))
        // L'anneau plein et la pastille Gmail, blancs tous les deux.
        case "gmail-plein": freeze(notice("cli", "615204", "Clinique Exemple", .gmail, minutes: 15, age: 5))
        case "reduit": freeze(sms, then: compact)
        case "reduit-deux": freeze(mail, sms, then: compact)
        case "reduit-long": freeze(mail, sms, notice("long", "XK4E-A5MW", "Assurance Exemple Mutuelle", .gmail, minutes: 5, age: 10), then: compact)
        case "reduit-sans-duree": freeze(notice("sms", "482913", "Banque Lumen", .messages, minutes: nil, age: 10), then: compact)
        case "reduit-copie": freeze(mail, sms) {
            $0.confirm(id: "sms", now: now - 10)
            $0.advance(to: now)
        }
        // Rien n'est figé : le pointeur et les clics agissent, comme dans la vraie app.
        case "joue":
            model.receive(mail)
            model.receive(sms)
        // Tout le parcours, sans clic, pour le filmer : un code, un deuxième, la réduction, puis l'un et l'autre expirent.
        case "parcours":
            showPulse()
            let start = Date() + 3
            func arrive(after delay: TimeInterval, _ id: String, _ code: String, _ sender: String, _ source: NoticeSource, domain: String? = nil, expiresAfter end: TimeInterval) {
                Timer.scheduledTimer(withTimeInterval: 3 + delay, repeats: false) { _ in
                    MainActor.assumeIsolated {
                        _ = model.receive(CodeNotice(id: id, code: DetectedCode(value: code, validMinutes: 10), sender: sender, senderDomain: domain, source: source, receivedAt: start + end - 600))
                    }
                }
            }
            arrive(after: 0, "mail", "730164", "Atelier Vélo", .gmail, domain: "atelier-velo.exemple", expiresAfter: 11)
            arrive(after: 2, "sms", "482913", "Banque Lumen", .messages, expiresAfter: 9.5)
        case "panne":
            var island = Island()
            island.warn(.gmail, now: now)
            model.freeze(island)
        case "reglages": showSettings()
        case let name? where name == "desinstaller" || updates[name] != nil: break
        case let name? where steps[name] != nil: showConnection(steps[name]!)
        default: freeze(sms)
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

    private static func notice(_ id: String, _ code: String, _ sender: String, _ source: NoticeSource, domain: String? = nil, minutes: Int?, age: TimeInterval) -> CodeNotice {
        CodeNotice(id: id, code: DetectedCode(value: code, validMinutes: minutes), sender: sender, senderDomain: domain, source: source, receivedAt: Date() - age)
    }

    /// Une marque inventée, au format des vrais logos.
    private static let logo = """
    <svg xmlns="http://www.w3.org/2000/svg" version="1.2" baseProfile="tiny-ps" viewBox="0 0 48 48"><title>Atelier Vélo</title><rect width="48" height="48" fill="#0f766e"/>\
    <g fill="none" stroke="#ffffff" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"><circle cx="14.5" cy="29" r="6.5"/><circle cx="33.5" cy="29" r="6.5"/>\
    <path d="M14.5 29l6-12h9l4 12M20.5 17l4 12 5-12M18 17h5M29.5 17l-1-3h4"/></g></svg>
    """

    /// Deux icônes de sites inventés : l'une a besoin d'une marge dans le rond, l'autre le remplit.
    private static let wideIcon = """
    <svg xmlns="http://www.w3.org/2000/svg" width="96" height="96" viewBox="0 0 96 96"><path d="M2 48L32 23v50z" fill="#e0342b"/><path d="M94 48L64 23v50z" fill="#1b56c4"/><circle cx="48" cy="48" r="10" fill="#1b56c4"/></svg>
    """
    private static let fullIcon = """
    <svg xmlns="http://www.w3.org/2000/svg" width="96" height="96" viewBox="0 0 96 96"><rect x="1" y="1" width="94" height="94" rx="20" fill="#f2b705"/><path d="M38 28v40h24" fill="none" stroke="#222222" stroke-width="10"/></svg>
    """

    private static func showBackdrop() {
        guard let screen = NSScreen.main, let path = Arguments.value("--fond"), let image = NSImage(contentsOfFile: path) else { return }
        show(screen.frame, level: .normal) { Image(nsImage: image).resizable().scaledToFill() }
        guard hasNotch else { return }
        // L'encoche réelle cache tout ce qui passe dessous.
        show(CGRect(x: screen.frame.midX - 90, y: screen.frame.maxY - 32, width: 180, height: 32), level: NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)) {
            UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12, style: .continuous).fill(.black)
        }
    }

    /// Un point qui bouge sans arrêt, en bas à droite du film : macOS ne finit pas d'enregistrer un écran immobile.
    private static func showPulse() {
        guard let screen = NSScreen.main else { return }
        show(CGRect(x: screen.frame.midX + 284, y: screen.frame.maxY - 296, width: 12, height: 12), level: .floating) {
            TimelineView(.animation(minimumInterval: 1 / 30)) { context in
                Circle().fill(.white).opacity(0.5 + 0.5 * sin(context.date.timeIntervalSinceReferenceDate * 6))
            }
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
