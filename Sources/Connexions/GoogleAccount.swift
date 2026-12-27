import CryptoKit
import Foundation
import Network
import Noyau
import Security

/// Ce qu'il faut pour se reconnecter à Gmail. Rangé dans le trousseau, nulle part ailleurs.
public struct GoogleAccount: Codable, Sendable {
    public let clientID: String
    let clientSecret: String
    public let email: String
    let refreshToken: String

    public var key: GoogleKey? { GoogleKey(id: clientID, secret: clientSecret) }
}

/// L'accord n'a pas été donné dans le navigateur, ou pas pour les mails.
public struct AccessRefused: LocalizedError {
    public var errorDescription: String? { "accord non donné dans le navigateur" }
}

/// Le trousseau de macOS. Il lie chaque secret à la version exacte de l'app qui l'a rangé : sans abonnement Apple, une autre version, même
/// signée pareil, devrait demander le mot de passe de la session. Chaque version range donc sa propre copie, sous un compte qui porte son empreinte.
public enum AccountStore {
    public static func load(service: String) throws -> GoogleAccount? { try read("gmail", service) }
    public static func save(_ account: GoogleAccount, service: String) throws { try write(account, "gmail", service) }
    public static func delete(service: String) throws { try remove("gmail", service) }

    /// La clé reste après une déconnexion : Google ne la montre qu'une fois, et sans l'accord elle n'ouvre rien.
    public static func loadKey(service: String) throws -> GoogleKey? {
        if let key: GoogleKey = try read("cle", service) { return key }
        // Laissée par une version remplacée à la main : macOS peut demander le mot de passe de la session.
        guard let old = others("cle", service).first, let found = try data(account: old, service) else { return nil }
        let key = try JSONDecoder().decode(GoogleKey.self, from: found)
        try saveKey(key, service: service)
        return key
    }
    public static func saveKey(_ key: GoogleKey, service: String) throws { try write(key, "cle", service) }
    public static func deleteKey(service: String) throws { try remove("cle", service) }

    private static let labels = ["gmail": "accès à Gmail", "cle": "clé Google"]

    // MARK: D'une version à l'autre

    /// Transmet les secrets à la nouvelle version, déjà vérifiée, juste avant une mise à jour. Par un tube : rien n'est écrit sur le disque.
    /// Faux si elle ne les a pas rangés : macOS demandera alors le mot de passe de la session.
    public static func hand(to program: URL, argument: String, service: String) -> Bool {
        var secrets: [String: Data] = [:]
        for name in labels.keys { secrets[name] = (try? data(name, service)) ?? nil }
        guard !secrets.isEmpty else { return true }
        // Si le programme s'arrête avant d'avoir lu, l'écriture échoue sans arrêter l'app.
        signal(SIGPIPE, SIG_IGN)
        let process = Process(), pipe = Pipe()
        process.executableURL = program
        process.arguments = [argument]
        process.standardInput = pipe
        do {
            try process.run()
            try pipe.fileHandleForWriting.write(contentsOf: JSONEncoder().encode(secrets))
            try pipe.fileHandleForWriting.close()
        } catch {
            if process.isRunning { process.terminate() }
            return false
        }
        let limit = Date() + 5
        while process.isRunning, Date() < limit { usleep(20_000) }
        guard !process.isRunning else {
            process.terminate()
            return false
        }
        return process.terminationStatus == 0
    }

    /// L'autre bout du tube.
    public static func receive(service: String) -> Bool {
        guard let input = try? FileHandle.standardInput.readToEnd(), let secrets = try? JSONDecoder().decode([String: Data].self, from: input),
              secrets.keys.allSatisfy({ labels[$0] != nil }) else { return false }
        return secrets.allSatisfy { (try? store($1, $0, service)) != nil }
    }

    /// Une version installée à la main n'a rien reçu : reprendre l'accès de la précédente. macOS demande le mot de passe de la session, une fois.
    /// `nil` si aucune autre version n'a laissé d'accès. Attend la réponse : ne pas appeler depuis le fil principal.
    public static func adopt(service: String) throws -> GoogleAccount? {
        guard let old = others("gmail", service).first else { return nil }
        guard let found = try data(account: old, service) else { return nil }
        let account = try JSONDecoder().decode(GoogleAccount.self, from: found)
        try save(account, service: service)
        // La clé fait partie de l'accès : inutile de demander une deuxième fois.
        if let key = account.key { try saveKey(key, service: service) }
        return account
    }

    /// Une fois cette version bien en place, les copies des autres ne servent plus.
    public static func forgetOthers(service: String) {
        for name in labels.keys where (try? data(name, service)) ?? nil != nil { try? removeOthers(name, service) }
    }

    // MARK: Trousseau

    /// L'empreinte du code de cette app : c'est elle que macOS compare.
    private static let version: String = {
        var code: SecCode?
        var fixed: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code, SecCodeCopyStaticCode(code, [], &fixed) == errSecSuccess, let fixed,
              SecCodeCopySigningInformation(fixed, [], &info) == errSecSuccess,
              let hash = (info as? [CFString: Any])?[kSecCodeInfoUnique] as? Data else { return "sans-signature" }
        return hash.prefix(8).map { String(format: "%02x", $0) }.joined()
    }()

    private static func own(_ name: String) -> String { "\(name)-\(version)" }

    private static func item(_ account: String, _ service: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }

    /// Les comptes rangés par d'autres versions, le plus récent d'abord. Lire leur nom ne demande rien.
    private static func others(_ name: String, _ service: String) -> [String] {
        let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecMatchLimit: kSecMatchLimitAll, kSecReturnAttributes: true]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let items = result as? [[CFString: Any]] else { return [] }
        func date(_ item: [CFString: Any]) -> Date { item[kSecAttrModificationDate] as? Date ?? .distantPast }
        return items.sorted { date($0) > date($1) }.compactMap { $0[kSecAttrAccount] as? String }
            // La version 1.0 (10) rangeait sans empreinte.
            .filter { $0 != own(name) && ($0 == name || $0.hasPrefix(name + "-")) }
    }

    private static func data(_ name: String, _ service: String) throws -> Data? { try data(account: own(name), service) }

    private static func data(account: String, _ service: String) throws -> Data? {
        var query = item(account, service)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw failure(status) }
        return data
    }

    private static func read<Value: Decodable>(_ name: String, _ service: String) throws -> Value? {
        try data(name, service).map { try JSONDecoder().decode(Value.self, from: $0) }
    }

    private static func write(_ value: some Encodable, _ name: String, _ service: String) throws { try store(JSONEncoder().encode(value), name, service) }

    private static func store(_ data: Data, _ name: String, _ service: String) throws {
        try removeOwn(name, service)
        var query = item(own(name), service)
        query[kSecValueData] = data
        query[kSecAttrLabel] = "Dynamic Notifications : \(labels[name] ?? name)"
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw failure(status) }
    }

    /// Partout : une copie oubliée serait reprise au lancement suivant.
    private static func remove(_ name: String, _ service: String) throws {
        try removeOwn(name, service)
        try removeOthers(name, service)
    }

    private static func removeOwn(_ name: String, _ service: String) throws {
        let status = SecItemDelete(item(own(name), service) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw failure(status) }
    }

    /// macOS refuse à l'app d'effacer elle-même la copie d'une autre version, mais pas à son outil `security`.
    private static func removeOthers(_ name: String, _ service: String) throws {
        for account in others(name, service) {
            let tool = Process()
            tool.executableURL = URL(filePath: "/usr/bin/security")
            tool.arguments = ["delete-generic-password", "-s", service, "-a", account]
            tool.standardOutput = FileHandle.nullDevice
            tool.standardError = FileHandle.nullDevice
            try tool.run()
            tool.waitUntilExit()
        }
        guard others(name, service).isEmpty else { throw failure(errSecAuthFailed) }
    }

    private static func failure(_ status: OSStatus) -> Error { NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
}

/// Donne un jeton valable à chaque connexion, et le renouvelle au besoin.
@MainActor
public final class GoogleSession {
    private let account: GoogleAccount
    private var token: (value: String, expiresAt: Date)?

    public init(account: GoogleAccount) { self.account = account }

    public func credentials() async throws -> (email: String, accessToken: String) {
        // La session IMAP dure autant que le jeton : en prendre un presque neuf.
        if let token, token.expiresAt.timeIntervalSinceNow > 3000 { return (account.email, token.value) }
        let tokens = try await GoogleClient.tokens(GoogleAuth.refreshBody(refreshToken: account.refreshToken, clientID: account.clientID, clientSecret: account.clientSecret))
        token = (tokens.accessToken, Date().addingTimeInterval(tokens.expiresIn))
        return (account.email, tokens.accessToken)
    }
}

enum GoogleClient {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        return URLSession(configuration: configuration)
    }()

    static func tokens(_ body: Data) async throws -> GoogleAuth.Tokens {
        var request = URLRequest(url: GoogleAuth.tokenURL)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await session.data(for: request)
        if (response as? HTTPURLResponse)?.statusCode == 200 { return try JSONDecoder().decode(GoogleAuth.Tokens.self, from: data) }
        switch GoogleAuth.errorCode(data) {
        case "invalid_grant": throw SignInNeeded(reason: "autorisation expirée ou retirée")
        case "invalid_client", "unauthorized_client": throw SignInNeeded(reason: "identifiant ou secret Google incorrect")
        case let code: throw ConnectionError.refused(code ?? "réponse inattendue de Google")
        }
    }
}

/// « Se connecter avec Google » : le navigateur demande l'accord, puis renvoie la réponse à ce Mac.
@MainActor
public final class GoogleSignIn {
    private var listener: NWListener?
    private var opening: CheckedContinuation<UInt16, Error>?
    private var waiter: CheckedContinuation<GoogleAuth.Callback, Error>?
    private var result: Result<GoogleAuth.Callback, Error>?
    private let state = GoogleSignIn.random()

    public init() {}

    public func run(clientID: String, clientSecret: String, open: (URL) -> Void) async throws -> GoogleAccount {
        let verifier = Self.random()
        let port = try await listen()
        defer { listener?.cancel() }
        let redirect = "http://127.0.0.1:\(port)"
        let challenge = GoogleAuth.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        open(GoogleAuth.signInURL(clientID: clientID, redirect: redirect, state: state, challenge: challenge))
        let timeout = Task {
            try await Task.sleep(for: .seconds(300))
            finish(.failure(ConnectionError.silent))
        }
        defer { timeout.cancel() }
        let callback = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<GoogleAuth.Callback, Error>) in
            if let result { continuation.resume(with: result) } else { waiter = continuation }
        }
        guard case .code(let code) = callback else { throw AccessRefused() }
        let tokens = try await GoogleClient.tokens(GoogleAuth.exchangeBody(code: code, clientID: clientID, clientSecret: clientSecret, redirect: redirect, verifier: verifier))
        // Annulé pendant l'échange avec Google.
        try Task.checkCancellation()
        guard tokens.allowsMail else { throw AccessRefused() }
        guard let refreshToken = tokens.refreshToken, let email = tokens.email else { throw ConnectionError.refused("autorisation incomplète") }
        return GoogleAccount(clientID: clientID, clientSecret: clientSecret, email: email, refreshToken: refreshToken)
    }

    public func cancel() { finish(.failure(CancellationError())) }

    /// À l'écoute sur ce Mac seulement, jamais sur le réseau.
    func listen() async throws -> UInt16 {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: parameters)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.answer(connection) }
        }
        return try await withCheckedThrowingContinuation { continuation in
            opening = continuation
            listener.stateUpdateHandler = { [weak self] state in
                MainActor.assumeIsolated {
                    guard let self, let opening = self.opening else { return }
                    switch state {
                    case .ready: opening.resume(returning: self.listener?.port?.rawValue ?? 0)
                    case .failed(let error): opening.resume(throwing: error)
                    case .cancelled: opening.resume(throwing: ConnectionError.closed)
                    default: return
                    }
                    self.opening = nil
                }
            }
            listener.start(queue: .main)
        }
    }

    private func answer(_ connection: NWConnection) {
        connection.start(queue: .main)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 14) { [weak self] data, _, _, _ in
            MainActor.assumeIsolated {
                guard let self else { return connection.cancel() }
                let line = String(decoding: data ?? Data(), as: UTF8.self).prefix { !$0.isNewline }
                let callback = GoogleAuth.callback(requestLine: String(line), state: self.state)
                let text = switch callback {
                case .code: "C’est fait. Tu peux fermer cette page et revenir à l’app."
                case .refused: "L’accès n’a pas été donné. Tu peux fermer cette page."
                case .unrelated: "Page inconnue."
                }
                let page = "<!doctype html><html lang=\"fr\"><meta charset=\"utf-8\"><title>Dynamic Notifications</title><p>\(text)</p></html>"
                let head = "HTTP/1.1 \(callback == .unrelated ? "404 Not Found" : "200 OK")\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(page.utf8.count)\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n"
                connection.send(content: Data((head + page).utf8), isComplete: true, completion: .contentProcessed { _ in
                    connection.cancel()
                    if callback != .unrelated { MainActor.assumeIsolated { self.finish(.success(callback)) } }
                })
            }
        }
    }

    private func finish(_ result: Result<GoogleAuth.Callback, Error>) {
        guard self.result == nil else { return }
        self.result = result
        waiter?.resume(with: result)
        waiter = nil
    }

    private static func random() -> String {
        GoogleAuth.base64URL(SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) })
    }
}
