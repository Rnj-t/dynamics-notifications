import Foundation
import Network
import Noyau

public enum ConnectionError: LocalizedError {
    case closed, silent, refused(String)

    public var errorDescription: String? {
        switch self {
        case .closed: "connexion coupée"
        case .silent: "aucune réponse"
        case .refused(let reason): "refus du serveur : \(reason)"
        }
    }
}

public struct MailServer: Sendable {
    let host: String
    let port: UInt16
    let isSecure: Bool
    public static let gmail = MailServer(host: "imap.gmail.com", port: 993, isSecure: true)
}

/// Une connexion IMAP. La boîte est ouverte par « EXAMINE », donc en lecture seule : rien n'est marqué comme lu.
@MainActor
final class ImapConnection {
    private let connection: NWConnection
    private var reader = ImapReader()
    private var responses: [ImapResponse] = []
    private var waiter: CheckedContinuation<ImapResponse, Error>?
    private var failure: Error?
    private var commands = 0
    private var isIdling = false
    /// Une arrivée annoncée pendant une autre commande : Gmail ne la répétera pas pendant l'attente.
    private var missedSignal: Date?
    private(set) var uidValidity: UInt32 = 0
    private(set) var uidNext: UInt32 = 0

    init(server: MailServer) {
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 10
        // Une connexion morte en silence ferait rater des codes : la sonder après une minute sans échange.
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 60
        tcp.keepaliveInterval = 15
        tcp.keepaliveCount = 3
        connection = NWConnection(host: NWEndpoint.Host(server.host), port: NWEndpoint.Port(rawValue: server.port)!,
                                  using: NWParameters(tls: server.isSecure ? NWProtocolTLS.Options() : nil, tcp: tcp))
    }

    func open(email: String, accessToken: String) async throws {
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                // « waiting » : pas de réseau. Échouer tout de suite, l'appelant réessaiera.
                case .failed(let error), .waiting(let error): self?.close(error)
                case .cancelled: self?.close(ConnectionError.closed)
                default: break
                }
            }
        }
        connection.start(queue: .main)
        receive()
        _ = try await next(within: 20)
        try await authenticate(GoogleAuth.imapResponse(email: email, accessToken: accessToken))
        for response in try await command("EXAMINE INBOX") {
            uidValidity = response.uidValidity ?? uidValidity
            uidNext = response.uidNext ?? uidNext
        }
        guard uidNext > 0 else { throw ConnectionError.refused("boîte de réception illisible") }
    }

    func close(_ error: Error = ConnectionError.closed) {
        guard failure == nil else { return }
        failure = error
        connection.cancel()
        waiter?.resume(throwing: error)
        waiter = nil
    }

    func command(_ text: String) async throws -> [ImapResponse] {
        let tag = nextTag()
        missedSignal = nil
        send("\(tag) \(text)")
        var result: [ImapResponse] = []
        while true {
            let response = try await next(within: 30)
            if response.exists != nil { missedSignal = Date() }
            guard let status = response.status(of: tag) else { result.append(response); continue }
            guard status == "OK" else { throw ConnectionError.refused(response.text) }
            return result
        }
    }

    /// Attend une arrivée. Rend l'heure du signal, ou `nil` si rien n'est venu pendant `limit` secondes.
    func idle(atMost limit: TimeInterval) async throws -> Date? {
        if let missedSignal {
            self.missedSignal = nil
            return missedSignal
        }
        let tag = nextTag()
        var signal: Date?
        send("\(tag) IDLE")
        isIdling = true
        let timer = Task {
            try await Task.sleep(for: .seconds(limit))
            finishIdle()
        }
        defer { timer.cancel(); isIdling = false }
        while true {
            let response = try await next(within: limit + 20)
            if let status = response.status(of: tag) {
                guard status == "OK" else { throw ConnectionError.refused(response.text) }
                return signal
            }
            if response.isBye { throw ConnectionError.closed }
            if response.exists != nil {
                signal = signal ?? Date()
                finishIdle()
            }
        }
    }

    func finishIdle() {
        guard isIdling else { return }
        isIdling = false
        send("DONE")
    }

    // MARK: - Échanges

    private func authenticate(_ answer: String) async throws {
        let tag = nextTag()
        send("\(tag) AUTHENTICATE XOAUTH2 \(answer)")
        while true {
            let response = try await next(within: 20)
            // En cas de refus, Gmail explique pourquoi puis attend une ligne vide.
            if response.isContinuation { send(""); continue }
            guard let status = response.status(of: tag) else { continue }
            guard status == "OK" else { throw ConnectionError.refused("identification refusée") }
            return
        }
    }

    private func nextTag() -> String {
        commands += 1
        return "a\(commands)"
    }

    private func send(_ line: String) {
        connection.send(content: Data("\(line)\r\n".utf8), completion: .contentProcessed { [weak self] error in
            if let error { MainActor.assumeIsolated { self?.close(error) } }
        })
    }

    private func next(within seconds: TimeInterval) async throws -> ImapResponse {
        if !responses.isEmpty { return responses.removeFirst() }
        if let failure { throw failure }
        let watchdog = Task {
            try await Task.sleep(for: .seconds(seconds))
            close(ConnectionError.silent)
        }
        defer { watchdog.cancel() }
        return try await withCheckedThrowingContinuation { waiter = $0 }
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self, self.failure == nil else { return }
                do {
                    if let data {
                        self.reader.append(data)
                        while let response = try self.reader.next() {
                            if let waiter = self.waiter { self.waiter = nil; waiter.resume(returning: response) } else { self.responses.append(response) }
                        }
                    }
                } catch { return self.close(error) }
                if isComplete || error != nil { return self.close(error ?? ConnectionError.closed) }
                self.receive()
            }
        }
    }
}
