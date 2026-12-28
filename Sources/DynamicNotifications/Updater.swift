import AppKit
import Connexions
import CryptoKit
import Noyau

/// Cherche les nouvelles versions publiées sur GitHub, les vérifie, puis remplace l'app quand elle ne sert pas.
@MainActor
final class Updater: ObservableObject {
    @Published private(set) var state = UpdateState.idle
    /// Les nouveautés de la version en cours d'installation, ou qui vient de l'être.
    @Published private(set) var news: [String] = []
    /// Un code est affiché : redémarrer le ferait disparaître.
    @Published var showsCode = false { didSet { if oldValue, !showsCode { quietSince = Date() } } }
    var openWindow: (() -> Void)?

    private struct Failure: Error { let message: String }

    private struct Staged {
        let app: URL
        let release: Release
    }

    /// L'app est lancée ainsi par la version qu'elle remplace, le temps de ranger l'accès à Gmail.
    static let receiveArgument = "--recevoir-acces"

    /// Un code en suit souvent un autre : attendre un peu après le dernier.
    private static let quiet: TimeInterval = 60
    private static let folder = URL.applicationSupportDirectory.appending(path: "Dynamic Notifications-mises-a-jour")
    /// Le script de remplacement y écrit le numéro d'une version qui n'a pas démarré.
    private static let refusedFile = folder.appending(path: "refusee")
    /// Laissé par l'app avant de se remplacer.
    private static let noteFile = folder.appending(path: "installation.json")

    private let settings: Settings
    /// Décrit la dernière version. `--maj` donne un fichier de ce Mac, pour les essais : la signature reste vérifiée.
    private let latest: URL
    private var staged: Staged?
    private var isInstalling = false
    private var timer: Timer?
    private var nextCheck = Date() + 15
    private var quietSince = Date.distantPast
    /// « Plus tard » : ne pas installer tout de suite après.
    private var postponedUntil = Date.distantPast

    static var version: String { info("CFBundleShortVersionString") ?? "?" }
    static var build: Int { info("CFBundleVersion").flatMap(Int.init) ?? 0 }
    /// « 1.0 (12) ».
    static var label: String { "\(version) (\(build))" }
    private static func info(_ key: String) -> String? { Bundle.main.object(forInfoDictionaryKey: key) as? String }
    private static var refused: Int? {
        (try? String(contentsOf: refusedFile, encoding: .utf8)).flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    init(settings: Settings) {
        self.settings = settings
        latest = Arguments.value("--maj").map { URL(filePath: $0) } ?? URL(string: "https://api.github.com/repos/Rnj-t/dynamics-notifications/releases/latest")!
    }

    /// « 1.0 (12) », quand une mise à jour est prête.
    var readyVersion: String? { if case .ready(let version) = state { version } else { nil } }

    func start() {
        readNote()
        // Un minuteur de six heures s'arrêterait pendant la veille : comparer l'heure réelle, régulièrement.
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer?.tolerance = 5
        // Après trente secondes, le script ne remettra plus l'ancienne version : elle n'a plus besoin de sa copie.
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { AccountStore.forgetOthers(service: Sources.service) }
    }

    /// Pour les captures.
    func show(_ state: UpdateState, news: [String]) { (self.state, self.news) = (state, news) }

    private func tick() {
        guard settings.updatesAutomatically, !isInstalling else { return }
        if staged != nil {
            if canRestart { install(asked: false) }
        } else if Date() >= nextCheck {
            check()
        }
    }

    /// Jamais pendant qu'un code est affiché ou qu'une fenêtre de l'app est ouverte.
    private var canRestart: Bool {
        !showsCode && Date() >= max(postponedUntil, quietSince + Self.quiet)
            && !NSApp.windows.contains { $0.styleMask.contains(.titled) && ($0.isVisible || $0.isMiniaturized) }
    }

    /// À la demande : la fenêtre suit la recherche, ou montre la mise à jour déjà prête.
    func checkNow() {
        openWindow?()
        check()
    }

    func check() {
        guard !Demo.isOn, !state.isBusy, staged == nil else { return }
        state = .searching
        nextCheck = Date() + 6 * 3600
        Task {
            do {
                if let found = try await fetch() {
                    staged = found
                    state = .ready(found.release.label)
                    Log.write("mise à jour prête : \(found.release.label)")
                } else {
                    state = .upToDate
                }
            } catch {
                let message = (error as? Failure)?.message ?? "Vérifie ta connexion, puis réessaie."
                state = .failed(state.step ?? .search, message)
                // Au réveil, le réseau n'est pas toujours prêt : ne pas attendre six heures.
                if !(error is Failure) { nextCheck = Date() + 15 * 60 }
                Log.write("mise à jour : \(message) \(error is Failure ? "" : error.localizedDescription)")
            }
        }
    }

    // MARK: Téléchargement

    /// Un fichier de ce Mac n'a pas de code de réponse.
    private static func status(_ response: URLResponse) -> Int { (response as? HTTPURLResponse)?.statusCode ?? 200 }

    private func fetch() async throws -> Staged? {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: latest)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (answer, response) = try await session.data(for: request)
        let status = Self.status(response)
        if status == 404 { return nil } // Aucune version publiée.
        guard status == 200 else { throw Failure(message: "GitHub a répondu par une erreur (\(status)).") }
        guard let release = Release(answer: answer, allowsFile: latest.isFileURL) else { throw Failure(message: "La version publiée est illisible.") }
        guard release.isUseful(current: Self.build, refused: Self.refused) else { return nil }

        let current = Bundle.main.bundleURL
        let files = FileManager.default
        // Une app ouverte depuis Téléchargements tourne parfois dans une copie en lecture seule.
        guard files.isWritableFile(atPath: current.deletingLastPathComponent().path), files.isWritableFile(atPath: current.path) else {
            throw Failure(message: "La version \(release.label) est disponible. Place l’app dans Applications pour qu’elle se mette à jour.")
        }

        news = release.news
        state = .downloading(release.label, received: 0, total: release.size)
        let (zip, fileResponse) = try await Download.file(from: release.download, session: session) { [weak self] bytes in
            Task { @MainActor in self?.received(bytes) }
        }
        defer { try? files.removeItem(at: zip) }
        guard Self.status(fileResponse) == 200 else { throw Failure(message: "GitHub n’a pas donné le fichier.") }
        state = .verifying(release.label)
        let work = Self.folder.appending(path: "nouvelle")
        try? files.removeItem(at: work)
        try files.createDirectory(at: work, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return try await Task.detached(priority: .utility) {
            let digest = try SHA256.hash(data: Data(contentsOf: zip)).map { String(format: "%02x", $0) }.joined()
            guard digest == release.sha256 else { throw Failure(message: "Le fichier téléchargé est abîmé.") }
            let unzip = Process()
            unzip.executableURL = URL(filePath: "/usr/bin/ditto")
            unzip.arguments = ["-x", "-k", zip.path, work.path]
            try unzip.run()
            unzip.waitUntilExit()
            guard unzip.terminationStatus == 0 else { throw Failure(message: "Le fichier téléchargé est illisible.") }
            let app = work.appending(path: "Dynamic Notifications.app")
            try Self.verify(app, build: release.build)
            return Staged(app: app, release: release)
        }.value
    }

    /// Les annonces arrivent parfois dans le désordre, et bien plus souvent que l'écran n'en a besoin.
    private func received(_ bytes: Int64) {
        guard case .downloading(let version, let shown, let total) = state, bytes >= total || bytes - shown > total / 100, bytes > shown else { return }
        state = .downloading(version, received: bytes, total: total)
    }

    /// La nouvelle app doit porter la même signature que celle-ci. Une compilation locale, sans certificat, ne se met donc pas à jour.
    private nonisolated static func verify(_ app: URL, build: Int) throws {
        var own: SecCode?
        var ownStatic: SecStaticCode?
        var requirement: SecRequirement?
        var new: SecStaticCode?
        guard SecCodeCopySelf([], &own) == errSecSuccess, let own,
              SecCodeCopyStaticCode(own, [], &ownStatic) == errSecSuccess, let ownStatic,
              SecCodeCopyDesignatedRequirement(ownStatic, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCreateWithPath(app as CFURL, [], &new) == errSecSuccess, let new else {
            throw Failure(message: "La signature n’a pas pu être lue.")
        }
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        guard SecStaticCodeCheckValidity(new, flags, requirement) == errSecSuccess else {
            throw Failure(message: "La nouvelle version n’a pas la même signature que celle-ci. Elle n’a pas été installée.")
        }
        // Une ancienne version, bien signée, ne doit pas passer pour une nouvelle.
        let plist = try Data(contentsOf: app.appending(path: "Contents/Info.plist"))
        let info = try PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any]
        guard info?["CFBundleVersion"] as? String == String(build) else { throw Failure(message: "Le numéro de la nouvelle version est inattendu.") }
    }

    // MARK: Remplacement

    /// À la demande : la fenêtre montre le redémarrage, ou l'erreur.
    func installNow() { if !showsCode { install(asked: true) } }

    /// Un script prend le relais : il attend la fermeture, remplace l'app, la relance, et remet l'ancienne en cas d'échec.
    private func install(asked: Bool) {
        guard let staged, !isInstalling else { return }
        do {
            try Self.verify(staged.app, build: staged.release.build)
            // Sans cette note, la mise à jour s'installe quand même : elle n'est seulement pas annoncée.
            let note = UpdateNote(version: staged.release.version, build: staged.release.build, news: staged.release.news, asked: asked)
            try? JSONEncoder().encode(note).write(to: Self.noteFile, options: .atomic)
            if !AccountStore.hand(to: staged.app.appending(path: "Contents/MacOS/DynamicNotifications"), argument: Self.receiveArgument, service: Sources.service) {
                Log.write("mise à jour : l'accès à Gmail n'a pas été transmis")
            }
            try Script.run("remplacer", [staged.app.path, Self.folder.path, String(staged.release.build)])
            isInstalling = true
            state = .restarting(staged.release.label)
            Log.write("mise à jour vers \(staged.release.label)")
            // Le temps de lire que l'app va se rouvrir.
            DispatchQueue.main.asyncAfter(deadline: .now() + (asked ? 1.2 : 0)) { NSApp.terminate(nil) }
        } catch {
            self.staged = nil
            try? FileManager.default.removeItem(at: Self.noteFile)
            let message = (error as? Failure)?.message ?? error.localizedDescription
            state = .failed(.restart, message)
            Log.write("mise à jour : \(message)")
        }
    }

    /// « Plus tard » : la mise à jour prête attend au moins une heure.
    func postpone() { postponedUntil = Date() + 3600 }

    /// Au premier lancement après une mise à jour : dire ce qui s'est passé, seulement si elle avait été demandée.
    private func readNote() {
        guard let data = try? Data(contentsOf: Self.noteFile) else { return }
        try? FileManager.default.removeItem(at: Self.noteFile)
        guard let note = try? JSONDecoder().decode(UpdateNote.self, from: data), let outcome = note.outcome(current: Self.build, refused: Self.refused) else { return }
        // Laisser le temps de lire : une recherche changerait ce que la fenêtre affiche.
        nextCheck = Date() + 3600
        news = note.news
        state = outcome
        if note.asked { openWindow?() }
    }

    func windowClosed() {
        switch state {
        case .installed, .rolledBack: state = .idle
        default: break
        }
    }
}
