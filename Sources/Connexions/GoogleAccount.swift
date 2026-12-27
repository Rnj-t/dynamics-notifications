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

public enum AccountStore {
    public static func load(service: String) throws -> GoogleAccount? { try read("gmail", service) }
    public static func save(_ account: GoogleAccount, service: String) throws { try write(account, "gmail", "accès à Gmail", service) }
    public static func delete(service: String) throws { try remove("gmail", service) }

    /// La clé reste après une déconnexion : Google ne la montre qu'une fois, et sans l'accord elle n'ouvre rien.
    public static func loadKey(service: String) throws -> GoogleKey? { try read("cle", service) }
    public static func saveKey(_ key: GoogleKey, service: String) throws { try write(key, "cle", "clé Google", service) }
    public static func deleteKey(service: String) throws { try remove("cle", service) }

    private static func item(_ name: String, _ service: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: name]
    }

    private static func read<Value: Decodable>(_ name: String, _ service: String) throws -> Value? {
        var query = item(name, service)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw failure(status) }
        return try JSONDecoder().decode(Value.self, from: data)
    }

    private static func write(_ value: some Encodable, _ name: String, _ label: String, _ service: String) throws {
        let data = try JSONEncoder().encode(value)
        try remove(name, service)
        var query = item(name, service)
        query[kSecValueData] = data
        query[kSecAttrLabel] = "Dynamics Notifications : \(label)"
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw failure(status) }
    }

    private static func remove(_ name: String, _ service: String) throws {
        let status = SecItemDelete(item(name, service) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw failure(status) }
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
                let page = "<!doctype html><html lang=\"fr\"><meta charset=\"utf-8\"><title>Dynamics Notifications</title><p>\(text)</p></html>"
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
