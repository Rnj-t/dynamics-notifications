import AppKit
import Connexions
import Noyau

/// L'app de mesure : un menu, des notifications standard et un fichier de mesures. L'encoche viendra dans la vraie app.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let service = "app.dynamicsnotifications.prototype.gmail"

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let notifier = Notifier()
    private let log = MeasureLog(url: AppDelegate.option("--mesures").map { URL(filePath: $0) } ?? MeasureLog.standard)
    private var island = Island()
    private var gmail: GmailWatcher?
    private var gmailState = GmailWatcher.State.stopped
    private var email: String?
    private var messages: MessagesWatcher?
    private var messagesState = MessagesWatcher.State.stopped
    private var signIn: GoogleSignIn?

    /// « --base chemin » : essayer avec une autre base que celle de Messages.
    static func option(_ name: String) -> String? {
        let arguments = CommandLine.arguments
        return arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Sans menu « Édition », ⌘V ne marche pas dans la fenêtre de connexion.
        let edit = NSMenu(title: "Édition")
        edit.addItem(withTitle: "Couper", action: #selector(NSText.cut), keyEquivalent: "x")
        edit.addItem(withTitle: "Copier", action: #selector(NSText.copy), keyEquivalent: "c")
        edit.addItem(withTitle: "Coller", action: #selector(NSText.paste), keyEquivalent: "v")
        edit.addItem(withTitle: "Tout sélectionner", action: #selector(NSText.selectAll), keyEquivalent: "a")
        let main = NSMenu()
        main.addItem(NSMenuItem())
        main.addItem(withTitle: "Édition", action: nil, keyEquivalent: "").submenu = edit
        NSApp.mainMenu = main

        item.button?.image = NSImage(systemSymbolName: "key.viewfinder", accessibilityDescription: "Codes, prototype")
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu

        notifier.start()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.gmail?.reconnect() }
        }
        messages = MessagesWatcher(database: Self.option("--base").map { URL(filePath: $0) } ?? MessagesWatcher.systemDatabase,
                                   onState: { [weak self] in self?.messagesState = $0 }, onArrival: { [weak self] in self?.receive($0) })
        messages?.start()
        do {
            if let account = try AccountStore.load(service: Self.service) { watch(account) }
        } catch {
            gmailState = .signInNeeded("trousseau illisible")
        }
    }

    func applicationWillTerminate(_ notification: Notification) { notifier.clear() }

    private func watch(_ account: GoogleAccount) {
        gmail?.stop()
        email = account.email
        let session = GoogleSession(account: account)
        gmail = GmailWatcher(credentials: { try await session.credentials() },
                             onState: { [weak self] in self?.gmailState = $0 }, onArrival: { [weak self] in self?.receive($0) })
        gmail?.start()
    }

    private func receive(_ arrival: Arrival) {
        // Déjà vu ou périmé, par exemple après une synchronisation iCloud : ne pas notifier.
        guard island.receive(arrival.notice, now: Date()) else { return }
        Task {
            await notifier.show(arrival.notice)
            let now = Date()
            log.add(Measure(source: arrival.notice.source, path: arrival.path, total: now.timeIntervalSince(arrival.notice.receivedAt),
                            processing: now.timeIntervalSince(arrival.signalAt)), at: now)
        }
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func line(_ text: String) { menu.addItem(withTitle: text, action: nil, keyEquivalent: "").isEnabled = false }
        func action(_ title: String, _ selector: Selector) { menu.addItem(withTitle: title, action: selector, keyEquivalent: "").target = self }

        line("Gmail : \(gmailText)")
        switch gmailState {
        case .stopped, .signInNeeded: action("Connecter Gmail…", #selector(connectGmail))
        default: action("Déconnecter Gmail", #selector(disconnectGmail))
        }
        menu.addItem(.separator())
        line("Messages : \(messagesText)")
        if messagesState == .failed(.notAllowed) { action("Donner l'accès à Messages…", #selector(openPrivacy)) }
        menu.addItem(.separator())
        if notifier.isRefused { line("Notifications refusées : à autoriser dans Réglages Système") }
        line(Measure.summary(log.measures, source: .gmail))
        line(Measure.summary(log.measures, source: .messages))
        action("Montrer le fichier des mesures", #selector(showLog))
        action("Essayer une notification", #selector(tryNotification))
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quitter", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    private var gmailText: String {
        switch gmailState {
        case .stopped: "non connecté"
        case .connecting: "connexion…"
        case .watching: "à l'écoute (\(email ?? ""))"
        case .retrying(let reason): "nouvel essai (\(reason))"
        case .signInNeeded(let reason): "à reconnecter (\(reason))"
        }
    }

    private var messagesText: String {
        switch messagesState {
        case .stopped: "arrêté"
        case .watching: "à l'écoute"
        case .failed(let error): error.localizedDescription
        }
    }

    @objc private func connectGmail() {
        guard signIn == nil else { return }
        let clientID = NSTextField(string: ""), secret = NSSecureTextField(string: "")
        clientID.placeholderString = "….apps.googleusercontent.com"
        let stack = NSStackView(views: [NSTextField(labelWithString: "Identifiant client"), clientID, NSTextField(labelWithString: "Secret du client"), secret])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.frame = NSRect(x: 0, y: 0, width: 320, height: 110)
        for field in [clientID, secret] { field.widthAnchor.constraint(equalToConstant: 320).isActive = true }
        let alert = NSAlert()
        alert.messageText = "Connecter Gmail"
        alert.informativeText = "Colle l'identifiant et le secret de ton projet Google. Ils restent dans le trousseau de ce Mac. Ton navigateur s'ouvre ensuite pour donner l'accès."
        alert.accessoryView = stack
        alert.addButton(withTitle: "Continuer")
        alert.addButton(withTitle: "Annuler")
        alert.window.initialFirstResponder = clientID
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let id = clientID.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let password = secret.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, !password.isEmpty else { return warn("Il manque l'identifiant ou le secret.") }

        let signIn = GoogleSignIn()
        self.signIn = signIn
        Task {
            defer { self.signIn = nil }
            do {
                let account = try await signIn.run(clientID: id, clientSecret: password) { NSWorkspace.shared.open($0) }
                try AccountStore.save(account, service: Self.service)
                watch(account)
            } catch {
                warn("La connexion à Gmail n'a pas abouti : \(error.localizedDescription).")
            }
        }
    }

    @objc private func disconnectGmail() {
        gmail?.stop()
        gmail = nil
        do { try AccountStore.delete(service: Self.service) } catch { warn("L'accès à Gmail n'a pas pu être effacé du trousseau.") }
    }

    @objc private func openPrivacy() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
    }

    @objc private func showLog() { NSWorkspace.shared.activateFileViewerSelecting([log.url]) }

    @objc private func tryNotification() {
        let notice = CodeNotice(id: "essai-\(UUID())", code: DetectedCode(value: "123456"), sender: "Essai", source: .messages, receivedAt: Date())
        Task { await notifier.show(notice) }
    }

    private func warn(_ text: String) {
        let alert = NSAlert()
        alert.messageText = text
        NSApp.activate()
        alert.runModal()
    }
}
