import AppKit
import Connexions
import Noyau

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = Settings(store: Demo.isOn ? Demo.store : .standard)
    private lazy var model = IslandModel(settings: settings)
    private lazy var panels = IslandPanels(model: model, settings: settings)
    private lazy var sources = Sources(onArrival: { [weak self] in _ = self?.model.receive($0) }, onFailure: { [weak self] in self?.model.warn($0) })
    private lazy var settingsWindow = SettingsWindow(settings: settings) { [weak self] in self?.tryCode() }
    private var item: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Deux copies montreraient chaque code deux fois.
        if let id = Bundle.main.bundleIdentifier, NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 { return NSApp.terminate(nil) }
        installMenus()
        _ = panels
        if Demo.isOn { return Demo.start(model: model, settings: settings, showSettings: settingsWindow.show) }
        model.onRepair = { [weak self] in self?.sources.repair($0) }
        sources.start(database: Arguments.value("--base").map { URL(filePath: $0) })
    }

    /// Rouvrir l'app depuis le Finder montre les réglages : c'est la seule façon d'y revenir si l'icône de la barre des menus est cachée.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        settingsWindow.show()
        return false
    }

    private func installMenus() {
        let edit = NSMenu(title: "Édition")
        // Sans ce menu, ⌘V ne marche pas dans la fenêtre de connexion.
        edit.addItem(withTitle: "Couper", action: #selector(NSText.cut), keyEquivalent: "x")
        edit.addItem(withTitle: "Copier", action: #selector(NSText.copy), keyEquivalent: "c")
        edit.addItem(withTitle: "Coller", action: #selector(NSText.paste), keyEquivalent: "v")
        edit.addItem(withTitle: "Tout sélectionner", action: #selector(NSText.selectAll), keyEquivalent: "a")
        let app = NSMenu()
        app.addItem(withTitle: "Réglages…", action: #selector(showSettings), keyEquivalent: ",").target = self
        app.addItem(withTitle: "Fermer", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        app.addItem(withTitle: "Quitter Dynamics Notifications", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        let main = NSMenu()
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = app
        main.addItem(withTitle: "Édition", action: nil, keyEquivalent: "").submenu = edit
        NSApp.mainMenu = main

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "ellipsis.rectangle", accessibilityDescription: "Dynamics Notifications")
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
        self.item = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func line(_ text: String) { menu.addItem(withTitle: text, action: nil, keyEquivalent: "").isEnabled = false }
        func action(_ title: String, _ selector: Selector, _ key: String = "") { menu.addItem(withTitle: title, action: selector, keyEquivalent: key).target = self }

        line("Gmail : \(gmailText)")
        switch sources.gmailState {
        case .stopped: action("Connecter Gmail…", #selector(connectGmail))
        case .signInNeeded: action("Reconnecter Gmail…", #selector(connectGmail))
        default: action("Déconnecter Gmail", #selector(disconnectGmail))
        }
        line("Messages : \(messagesText)")
        if sources.messagesState == .failed(.notAllowed) { action("Autoriser l’accès à Messages…", #selector(openPrivacy)) }
        menu.addItem(.separator())
        action("Recevoir un code d’essai", #selector(tryCode))
        action("Réglages…", #selector(showSettings), ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quitter", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    private var gmailText: String {
        switch sources.gmailState {
        case .stopped: "non connecté"
        case .connecting: "connexion…"
        case .watching: "à l’écoute (\(sources.email ?? ""))"
        case .retrying(let reason): "nouvel essai (\(reason))"
        case .signInNeeded(let reason): "à reconnecter (\(reason))"
        }
    }

    private var messagesText: String {
        switch sources.messagesState {
        case .stopped: "arrêté"
        case .watching: "à l’écoute"
        case .failed(let error): error.localizedDescription
        }
    }

    @objc private func showSettings() { settingsWindow.show() }
    @objc private func connectGmail() { sources.connectGmail() }
    @objc private func disconnectGmail() { sources.disconnectGmail() }
    @objc private func openPrivacy() { sources.openPrivacy() }

    @objc private func tryCode() {
        // Une minute suffit pour un essai, et un nouvel essai remplace le précédent.
        model.receive(CodeNotice(id: "essai-\(UUID())", code: DetectedCode(value: "123456", validMinutes: 1), sender: "Code d’essai", source: .messages, receivedAt: Date()))
    }
}
