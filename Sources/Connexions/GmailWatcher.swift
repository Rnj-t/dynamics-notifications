import Foundation
import Network
import Noyau

/// Un code trouvé, et de quoi mesurer le temps qu'il a mis.
public struct Arrival: Sendable {
    public let notice: CodeNotice
    public let path: Measure.Path
    public let signalAt: Date
}

/// L'autorisation donnée par Google manque ou a été retirée : inutile de réessayer seul.
public struct SignInNeeded: LocalizedError {
    let reason: String
    public var errorDescription: String? { reason }
}

/// Garde une connexion ouverte avec Gmail, qui signale chaque mail (IMAP IDLE).
@MainActor
public final class GmailWatcher {
    public enum State: Equatable, Sendable { case stopped, connecting, watching, retrying(String), signInNeeded(String) }

    /// Relancer l'attente souvent : des connexions meurent sans prévenir après une quinzaine de minutes.
    private let idleLimit: TimeInterval
    /// Gmail ferme la session quand le jeton expire, au bout d'une heure : ouvrir la suivante avant.
    private let renewAfter: TimeInterval
    /// Au-delà, un code est périmé.
    private static let recent: TimeInterval = 3600
    private static let mailLimit = 131_072

    private let server: MailServer
    private let credentials: @MainActor () async throws -> (email: String, accessToken: String)
    private let onArrival: @MainActor (Arrival) -> Void
    private let onState: @MainActor (State) -> Void
    private var worker: Task<Void, Never>?
    private var pause: Task<Void, Error>?
    private var renewal: Task<Void, Never>?
    private var current: ImapConnection?
    private var spare: ImapConnection?
    private var openedAt: Date?
    private var isUrgent = false
    private var uidValidity: UInt32?
    private var lastUID: UInt32 = 0
    private let network = NWPathMonitor()
    private var lastPath: [String]?

    public init(server: MailServer = .gmail, idleLimit: TimeInterval = 300, renewAfter: TimeInterval = 2700,
                credentials: @escaping @MainActor () async throws -> (email: String, accessToken: String),
                onState: @escaping @MainActor (State) -> Void, onArrival: @escaping @MainActor (Arrival) -> Void) {
        self.server = server
        self.idleLimit = idleLimit
        self.renewAfter = renewAfter
        self.credentials = credentials
        self.onState = onState
        self.onArrival = onArrival
    }

    public func start() {
        guard worker == nil else { return }
        network.pathUpdateHandler = { [weak self] path in
            let interfaces = path.status == .satisfied ? path.availableInterfaces.map(\.name) : []
            MainActor.assumeIsolated {
                guard let self else { return }
                defer { self.lastPath = interfaces }
                if let last = self.lastPath, last != interfaces, !interfaces.isEmpty { self.reconnect() }
            }
        }
        network.start(queue: .main)
        worker = Task { await run() }
    }

    /// Définitif : pour reprendre, créer un autre objet.
    public func stop() {
        worker?.cancel()
        pause?.cancel()
        renewal?.cancel()
        network.cancel()
        current?.close()
        spare?.close()
        onState(.stopped)
    }

    /// Au réveil du Mac ou après un changement de réseau, l'ancienne connexion ne vaut plus rien.
    public func reconnect() {
        isUrgent = true
        pause?.cancel()
        spare?.close()
        spare = nil
        current?.close()
    }

    private func run() async {
        var failures = 0
        while !Task.isCancelled {
            do {
                onState(.connecting)
                isUrgent = false
                let connection = ImapConnection(server: server)
                current = connection
                try await open(connection)
                adopt(connection)
                onState(.watching)
                try await watch()
            } catch let error as SignInNeeded {
                current?.close()
                return onState(.signInNeeded(error.reason))
            } catch {
                current?.close()
                if Task.isCancelled { return }
                // Une connexion qui a tenu un moment : l'échec est nouveau, réessayer vite.
                if let openedAt, Date().timeIntervalSince(openedAt) > 60 { failures = 0 }
                openedAt = nil
                let delays: [TimeInterval] = [0.5, 2, 5, 10, 30]
                if !isUrgent {
                    onState(.retrying(error.localizedDescription))
                    let delay = delays[min(failures, delays.count - 1)]
                    pause = Task { try await Task.sleep(for: .seconds(delay)) }
                    _ = try? await pause?.value
                    failures += 1
                } else {
                    // Le réseau revient par étapes après un réveil : laisser un court instant.
                    try? await Task.sleep(for: .seconds(0.3))
                    failures = 0
                }
            }
        }
    }

    private func open(_ connection: ImapConnection) async throws {
        let (email, accessToken) = try await credentials()
        try await connection.open(email: email, accessToken: accessToken)
    }

    private func adopt(_ connection: ImapConnection) {
        current = connection
        openedAt = Date()
        // La première fois, partir du dernier mail : ceux d'avant le lancement ne comptent pas.
        if uidValidity != connection.uidValidity {
            uidValidity = connection.uidValidity
            lastUID = connection.uidNext - 1
        }
    }

    private func watch() async throws {
        try await check()
        while !Task.isCancelled {
            if let next = spare {
                spare = nil
                current?.close()
                adopt(next)
                try await check()
            }
            if renewal == nil, let openedAt, Date().timeIntervalSince(openedAt) > renewAfter { renew() }
            guard let connection = current else { throw ConnectionError.closed }
            if let signal = try await connection.idle(atMost: idleLimit) {
                try await collect("\(lastUID + 1):*", path: .signal, signalAt: signal)
            } else {
                try await check()
            }
        }
    }

    /// Ouvre la connexion suivante pendant que l'actuelle continue d'attendre : aucun trou.
    private func renew() {
        renewal = Task {
            defer { renewal = nil }
            let next = ImapConnection(server: server)
            do { try await open(next) } catch { return next.close() }
            guard !Task.isCancelled, !isUrgent else { return next.close() }
            spare = next
            current?.finishIdle()
        }
    }

    /// Cherche les mails arrivés sans signal, sans télécharger les vieux.
    private func check() async throws {
        guard let current else { throw ConnectionError.closed }
        let now = Date()
        let found = try await current.command("UID FETCH \(lastUID + 1):* (UID INTERNALDATE)").compactMap(\.received).filter { $0.uid > lastUID }
        let recent = found.filter { now.timeIntervalSince($0.date) < Self.recent }.map(\.uid)
        if !recent.isEmpty {
            try await collect(recent.map(String.init).joined(separator: ","), path: .check, signalAt: now)
        }
        lastUID = max(lastUID, found.map(\.uid).max() ?? 0)
    }

    private func collect(_ range: String, path: Measure.Path, signalAt: Date) async throws {
        guard let current, let uidValidity else { throw ConnectionError.closed }
        let mails = try await current.command("UID FETCH \(range) (UID INTERNALDATE BODY.PEEK[]<0.\(Self.mailLimit)>)").compactMap(\.fetched)
        // « 12:* » rend toujours le dernier mail, même déjà lu.
        for mail in mails where mail.uid > lastUID {
            lastUID = max(lastUID, mail.uid)
            // Hors du fil de l'interface : un gros mail ne doit pas la figer.
            let read = await Task.detached(priority: .userInitiated) {
                let message = MailMessage(mail.content)
                return message.detectCode().map { ($0, message.sender, message.senderDomain) }
            }.value
            guard let (code, sender, domain) = read else { continue }
            let notice = CodeNotice(id: "gmail-\(uidValidity)-\(mail.uid)", code: code, sender: sender, senderDomain: domain, source: .gmail, receivedAt: mail.receivedAt)
            onArrival(Arrival(notice: notice, path: path, signalAt: signalAt))
        }
    }
}
