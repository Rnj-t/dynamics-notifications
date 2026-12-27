import AppKit
import Connexions
import Noyau

/// Gmail et Messages : les écoute, et signale une seule fois une source qui s'arrête.
@MainActor
final class Sources {
    private static let service = "app.dynamicsnotifications.gmail"

    private(set) var gmailState = GmailWatcher.State.stopped
    private(set) var messagesState = MessagesWatcher.State.stopped
    private(set) var email: String?
    private var gmail: GmailWatcher?
    private var messages: MessagesWatcher?
    private var signIn: GoogleSignIn?
    private let onArrival: (CodeNotice) -> Void
    private let onFailure: (NoticeSource) -> Void

    init(onArrival: @escaping (CodeNotice) -> Void, onFailure: @escaping (NoticeSource) -> Void) {
        self.onArrival = onArrival
        self.onFailure = onFailure
    }

    /// `database` : une autre base que celle de Messages, pour les essais.
    func start(database: URL?) {
        messages = MessagesWatcher(database: database ?? MessagesWatcher.systemDatabase, onState: { [weak self] state in
            guard let self else { return }
            // Pas encore autorisé n'est pas une panne : seul un accès perdu en cours de route se signale.
            if case .failed = state, messagesState == .watching { onFailure(.messages) }
            messagesState = state
        }, onArrival: { [weak self] in self?.onArrival($0.notice) })
        messages?.start()
        // Avec une base d'essai, le vrai compte Gmail n'est pas touché.
        guard database == nil else { return }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.gmail?.reconnect() }
        }
        do {
            if let account = try AccountStore.load(service: Self.service) { watch(account) }
        } catch {
            gmailState = .signInNeeded("trousseau illisible")
            onFailure(.gmail)
        }
    }

    private func watch(_ account: GoogleAccount) {
        gmail?.stop()
        email = account.email
        let session = GoogleSession(account: account)
        gmail = GmailWatcher(credentials: { try await session.credentials() }, onState: { [weak self] state in
            guard let self else { return }
            if case .signInNeeded = state, gmailState != state { onFailure(.gmail) }
            gmailState = state
        }, onArrival: { [weak self] in self?.onArrival($0.notice) })
        gmail?.start()
    }

    func repair(_ source: NoticeSource) {
        if source == .gmail { connectGmail() } else { openPrivacy() }
    }

    func openPrivacy() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
    }

    /// Provisoire : le parcours de connexion aura sa propre fenêtre au premier lancement.
    func connectGmail() {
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
        alert.informativeText = "Colle l’identifiant et le secret de ton projet Google. Ils restent dans le trousseau de ce Mac. Ton navigateur s’ouvre ensuite pour donner l’accès."
        alert.accessoryView = stack
        alert.addButton(withTitle: "Continuer")
        alert.addButton(withTitle: "Annuler")
        alert.window.initialFirstResponder = clientID
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let id = clientID.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let password = secret.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, !password.isEmpty else { return warn("Il manque l’identifiant ou le secret.", "Rien n’a changé. Recommence avec les deux.") }
        let signIn = GoogleSignIn()
        self.signIn = signIn
        Task {
            defer { self.signIn = nil }
            do {
                let account = try await signIn.run(clientID: id, clientSecret: password) { NSWorkspace.shared.open($0) }
                try AccountStore.save(account, service: Self.service)
                watch(account)
            } catch {
                warn("La connexion à Gmail n’a pas abouti", "\(error.localizedDescription). Messages continue. Réessaie depuis le menu de l’app.")
            }
        }
    }

    func disconnectGmail() {
        gmail?.stop()
        gmail = nil
        do { try AccountStore.delete(service: Self.service) } catch {
            warn("L’accès à Gmail est encore dans le trousseau", "Gmail n’est plus lu, mais l’accès n’a pas pu être effacé. Supprime « \(Self.service) » dans l’app Trousseaux d’accès.")
        }
    }

    private func warn(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate()
        alert.runModal()
    }
}
