import AppKit
import Connexions
import Noyau

/// Gmail et Messages : les écoute, et signale une seule fois une source qui s'arrête.
@MainActor
final class Sources: ObservableObject {
    static let service = "app.dynamicnotifications.gmail"

    @Published private(set) var gmailState = GmailWatcher.State.stopped
    @Published private(set) var messagesState = MessagesWatcher.State.stopped
    @Published private(set) var email: String?
    /// Les sources qui ont déjà donné un code depuis le lancement.
    @Published private(set) var received: Set<NoticeSource> = []
    private var gmail: GmailWatcher?
    private var messages: MessagesWatcher?
    private var signIn: GoogleSignIn?
    private let onArrival: (CodeNotice) -> Void
    private let onFailure: (NoticeSource) -> Void

    init(onArrival: @escaping (CodeNotice) -> Void, onFailure: @escaping (NoticeSource) -> Void) {
        self.onArrival = onArrival
        self.onFailure = onFailure
    }

    /// Pour les captures : tout est connecté, sans rien lire.
    func showExample() { (gmailState, messagesState, email) = (.watching, .watching, "ton.adresse@gmail.com") }

    /// `database` : une autre base que celle de Messages, pour les essais.
    func start(database: URL?) {
        messages = MessagesWatcher(database: database ?? MessagesWatcher.systemDatabase, onState: { [weak self] state in
            guard let self else { return }
            // Pas encore autorisé n'est pas une panne : seul un accès perdu en cours de route se signale.
            if case .failed = state, messagesState == .watching { onFailure(.messages) }
            messagesState = state
        }, onArrival: { [weak self] in self?.receive($0.notice) })
        messages?.start()
        // Avec une base d'essai, le vrai compte Gmail n'est pas touché.
        guard database == nil else { return }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.gmail?.reconnect() }
        }
        do {
            if let account = try AccountStore.load(service: Self.service) { watch(account) } else { adopt() }
        } catch {
            gmailState = .signInNeeded("trousseau illisible")
            onFailure(.gmail)
        }
    }

    /// L'accès laissé par une version précédente, quand celle-ci a été installée à la main.
    private func adopt() {
        Task {
            // macOS peut demander le mot de passe de la session : l'app continue pendant ce temps.
            let result = await Task.detached { Result { try AccountStore.adopt(service: Self.service) } }.value
            guard gmailState == .stopped else { return }
            switch result {
            case .success(let account): if let account { watch(account) }
            case .failure:
                gmailState = .signInNeeded("accès au trousseau refusé")
                onFailure(.gmail)
            }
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
        }, onArrival: { [weak self] in self?.receive($0.notice) })
        gmail?.start()
    }

    private func receive(_ notice: CodeNotice) {
        received.insert(notice.source)
        onArrival(notice)
    }

    func openPrivacy() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
    }

    var savedKey: GoogleKey? {
        if let key = try? AccountStore.loadKey(service: Self.service) { return key }
        return (try? AccountStore.load(service: Self.service))?.key
    }

    func save(_ key: GoogleKey) throws { try AccountStore.saveKey(key, service: Self.service) }

    /// `open` ouvre la page de Google dans le navigateur.
    func signIn(_ key: GoogleKey, open: (URL) -> Void) async -> Result<Void, Error> {
        let signIn = GoogleSignIn()
        self.signIn = signIn
        defer { if self.signIn === signIn { self.signIn = nil } }
        do {
            let account = try await signIn.run(clientID: key.clientID, clientSecret: key.clientSecret, open: open)
            try AccountStore.save(account, service: Self.service)
            watch(account)
            return .success(())
        } catch {
            return .failure(error)
        }
    }

    func cancelSignIn() {
        signIn?.cancel()
        signIn = nil
    }

    func disconnectGmail() {
        gmail?.stop()
        gmail = nil
        email = nil
        received.remove(.gmail)
        do { try AccountStore.delete(service: Self.service) } catch {
            warn("L’accès à Gmail est encore dans le trousseau", "Gmail n’est plus lu, mais l’accès n’a pas pu être effacé. Supprime « \(Self.service) » dans l’app Trousseaux d’accès.")
        }
    }

    /// Avant une désinstallation : l'accès et la clé quittent le trousseau, que les réglages soient gardés ou non.
    func forgetGmail() throws {
        gmail?.stop()
        gmail = nil
        try AccountStore.delete(service: Self.service)
        try AccountStore.deleteKey(service: Self.service)
    }

    private func warn(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate()
        alert.runModal()
    }
}
