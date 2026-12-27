import AppKit
import Combine
import Connexions
import Noyau

/// Les étapes pour connecter Gmail et Messages.
@MainActor
final class ConnectionModel: ObservableObject {
    enum Step: Equatable {
        case start
        case gmailIntro, gmailKey, gmailManual, gmailReady, gmailWaiting, gmailHelp, gmailRefused, gmailDone
        case gmailWrongFile(GoogleKey.Failure)
        case gmailFailed(String)
        case messagesIntro, messagesGuide, messagesEmpty, messagesTransfer, messagesDone
    }

    @Published private(set) var step = Step.start { didSet { if step != oldValue { onStep?(step) } } }
    /// Le fichier de la clé, tant qu'il est encore dans les téléchargements.
    @Published private(set) var file: URL?
    @Published var trashesFile = true
    @Published private(set) var fileProblem = false
    @Published private(set) var stillDenied = false

    let sources: Sources
    var onStep: ((Step) -> Void)?
    private let store: UserDefaults
    private var key: GoogleKey?
    private var signIn: Task<Void, Never>?
    private var page: URL?
    private var changes: Set<AnyCancellable> = []

    /// macOS peut rouvrir l'app pour appliquer l'accès : s'en souvenir pour reprendre ici.
    private static let pending = "connexionMessages"
    private static let seen = "connexionVue"

    init(sources: Sources, store: UserDefaults) {
        self.sources = sources
        self.store = store
        sources.$messagesState.removeDuplicates().sink { [weak self] in self?.follow($0) }.store(in: &changes)
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.checkBack() }.store(in: &changes)
    }

    /// Au lancement : reprendre l'accès à Messages, ou montrer la fenêtre la première fois.
    func resume(isTrial: Bool) -> Bool {
        if store.bool(forKey: Self.pending) {
            connectMessages()
            return true
        }
        guard !isTrial, !store.bool(forKey: Self.seen) else { return false }
        store.set(true, forKey: Self.seen)
        step = .start
        return true
    }

    func go(_ step: Step) { self.step = step }

    // MARK: Gmail

    func connectGmail() {
        if signIn != nil { return step = .gmailWaiting }
        switch sources.gmailState {
        case .stopped, .signInNeeded: break
        default: return step = .gmailDone
        }
        key = sources.savedKey
        file = nil
        step = key == nil ? .gmailIntro : .gmailReady
    }

    /// Depuis l'encoche : la clé est là, il ne manque que l'accord.
    func reconnectGmail() {
        connectGmail()
        if step == .gmailReady { startSignIn() }
    }

    func openKeyPage() { NSWorkspace.shared.open(URL(string: "https://console.cloud.google.com/auth/overview/personal")!) }

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        panel.message = "Choisis le fichier « client_secret_….json » téléchargé chez Google."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        read(url)
    }

    func read(_ url: URL) {
        do {
            // Une clé pèse moins d'un kilo-octet : ne pas charger n'importe quel fichier.
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size < 65_536 else { throw GoogleKey.Failure.notAKey }
            key = try GoogleKey(file: Data(contentsOf: url))
            file = url
            trashesFile = true
            step = .gmailReady
        } catch {
            step = .gmailWrongFile(error as? GoogleKey.Failure ?? .notAKey)
        }
    }

    /// Faux si les valeurs ne peuvent pas être les bonnes.
    func enter(id: String, secret: String) -> Bool {
        guard let typed = GoogleKey(id: id, secret: secret) else { return false }
        key = typed
        file = nil
        step = .gmailReady
        return true
    }

    func startSignIn() {
        guard let key else { return step = .gmailKey }
        do { try sources.save(key) } catch {
            return step = .gmailFailed("Le trousseau de ce Mac a refusé la clé. Rien n’a été envoyé à Google.")
        }
        // Seulement une fois la clé rangée : Google ne la montre pas deux fois.
        if let file, trashesFile { fileProblem = (try? FileManager.default.trashItem(at: file, resultingItemURL: nil)) == nil }
        file = nil
        cancelSignIn()
        step = .gmailWaiting
        signIn = Task {
            let result = await sources.signIn(key) { [weak self] url in
                self?.page = url
                NSWorkspace.shared.open(url)
            }
            guard !Task.isCancelled else { return }
            signIn = nil
            page = nil
            switch result {
            case .success: step = .gmailDone
            case .failure(is AccessRefused): step = .gmailRefused
            case .failure(let error): step = .gmailFailed("Motif : \(error.localizedDescription).")
            }
            onStep?(step)
        }
    }

    func reopenPage() { if let page { NSWorkspace.shared.open(page) } else { startSignIn() } }

    func cancelSignIn() {
        signIn?.cancel()
        signIn = nil
        page = nil
        sources.cancelSignIn()
    }

    func sendTrialMail() {
        if let email = sources.email { NSWorkspace.shared.open(GoogleAuth.trialMailURL(email: email)) }
    }

    // MARK: Messages

    func connectMessages() {
        switch sources.messagesState {
        case .watching: arrived()
        case .failed(.noDatabase): step = .messagesEmpty
        default: step = store.bool(forKey: Self.pending) ? .messagesGuide : .messagesIntro
        }
    }

    func openPrivacy() {
        store.set(true, forKey: Self.pending)
        stillDenied = false
        sources.openPrivacy()
    }

    func openMessages() {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.MobileSMS") {
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        }
    }

    func leaveMessages() {
        store.removeObject(forKey: Self.pending)
        step = .start
    }

    /// macOS n'applique parfois l'accès qu'à une app relancée.
    func relaunch() {
        store.set(true, forKey: Self.pending)
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; exec /usr/bin/open \"$2\"", "sh", "\(getpid())", Bundle.main.bundlePath]
        if (try? process.run()) != nil { NSApp.terminate(nil) }
    }

    private func follow(_ state: MessagesWatcher.State) {
        switch (state, step) {
        case (.watching, .messagesGuide), (.watching, .messagesEmpty): arrived()
        case (.failed(.noDatabase), .messagesGuide): step = .messagesEmpty
        case (.failed(.notAllowed), .messagesEmpty): step = .messagesGuide
        default: break
        }
    }

    private func arrived() {
        store.removeObject(forKey: Self.pending)
        stillDenied = false
        step = .messagesTransfer
    }

    /// De retour des réglages, toujours sans accès : le plus souvent, un autre dossier a été choisi.
    private func checkBack() {
        guard step == .messagesGuide, store.bool(forKey: Self.pending), sources.messagesState != .watching else { return }
        stillDenied = true
    }
}
