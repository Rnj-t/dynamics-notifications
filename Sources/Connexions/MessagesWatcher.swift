import Foundation
import Noyau
import SQLite3

public enum MessagesError: LocalizedError, Equatable {
    case notAllowed, noDatabase, unreadable(String)

    public var errorDescription: String? {
        switch self {
        case .notAllowed: "accès à donner"
        case .noDatabase: "l'app Messages n'a jamais servi sur ce Mac"
        case .unreadable(let reason): "lecture impossible (\(reason))"
        }
    }
}

struct MessageRow: Equatable {
    let id: Int64
    let guid: String
    let text: String?
    let sender: String
    let date: Date
}

/// Lit la base de Messages sans jamais y écrire.
struct MessagesDatabase {
    let url: URL

    func lastID() throws -> Int64 {
        try query("SELECT IFNULL(MAX(ROWID), 0) FROM message") { sqlite3_column_int64($0, 0) }.first ?? 0
    }

    /// Les messages reçus après `id`, et ceux de `pending`, dont le texte manquait.
    func messages(after id: Int64, pending: [Int64]) throws -> [MessageRow] {
        try query("""
            SELECT m.ROWID, m.guid, m.text, m.attributedBody, m.date, h.id FROM message m LEFT JOIN handle h ON h.ROWID = m.handle_id
            WHERE m.is_from_me = 0 AND (m.ROWID > \(id) OR m.ROWID IN (\(pending.map(String.init).joined(separator: ",")))) ORDER BY m.ROWID
            """) { row in
            MessageRow(id: sqlite3_column_int64(row, 0), guid: Self.text(row, 1) ?? "",
                       text: MessageRecord.text(plain: Self.text(row, 2), attributedBody: Self.data(row, 3)),
                       sender: Self.text(row, 5) ?? "Expéditeur inconnu", date: MessageRecord.date(sqlite3_column_int64(row, 4)))
        }
    }

    private func query<Value>(_ sql: String, _ read: (OpaquePointer) -> Value) throws -> [Value] {
        // SQLite ne distingue pas « fichier absent » et « accès refusé » : le système, si.
        let file = Darwin.open(url.path, O_RDONLY)
        guard file >= 0 else { throw errno == ENOENT ? MessagesError.noDatabase : MessagesError.notAllowed }
        Darwin.close(file)
        // Rouvrir à chaque lecture coûte peu et suit la base si Messages la remplace.
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { throw failure(database) }
        sqlite3_busy_timeout(database, 250)
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw failure(database) }
        var result: [Value] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: result.append(read(statement))
            case SQLITE_DONE: return result
            default: throw failure(database)
            }
        }
    }

    private func failure(_ database: OpaquePointer?) -> MessagesError {
        let code = sqlite3_errcode(database)
        return code == SQLITE_AUTH || code == SQLITE_PERM ? .notAllowed : .unreadable("SQLite \(code)")
    }

    private static func text(_ row: OpaquePointer, _ column: Int32) -> String? {
        sqlite3_column_text(row, column).map { String(cString: $0) }
    }

    private static func data(_ row: OpaquePointer, _ column: Int32) -> Data? {
        sqlite3_column_blob(row, column).map { Data(bytes: $0, count: Int(sqlite3_column_bytes(row, column))) }
    }
}

/// Surveille l'arrivée de SMS et d'iMessage : macOS signale chaque écriture, et une vérification régulière sert de secours.
@MainActor
public final class MessagesWatcher {
    public enum State: Equatable, Sendable { case stopped, watching, failed(MessagesError) }

    public nonisolated static let systemDatabase = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Messages/chat.db")

    private let database: MessagesDatabase
    private let interval: TimeInterval
    private let onArrival: @MainActor (Arrival) -> Void
    private let onState: @MainActor (State) -> Void
    private var state = State.stopped { didSet { if state != oldValue { onState(state) } } }
    private var timer: Timer?
    private var writes: DispatchSourceFileSystemObject?
    private var rereads: Task<Void, Error>?
    private var lastID: Int64?
    /// Messages écrit parfois la ligne avant son texte : y revenir pendant dix secondes.
    private var pending: [Int64: Date] = [:]

    public init(database: URL = systemDatabase, interval: TimeInterval = 2,
                onState: @escaping @MainActor (State) -> Void, onArrival: @escaping @MainActor (Arrival) -> Void) {
        self.database = MessagesDatabase(url: database)
        self.interval = interval
        self.onState = onState
        self.onArrival = onArrival
    }

    public func start() {
        guard timer == nil else { return }
        check(path: .check)
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check(path: .check) }
        }
        // « common » : continuer aussi quand un menu est ouvert.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        rereads?.cancel()
        writes?.cancel()
        writes = nil
        state = .stopped
    }

    /// macOS signale l'écriture avant que SQLite l'ait terminée : relire juste après, sinon le message attendrait la vérification suivante.
    private func checkAfterWrite() {
        let signalAt = Date()
        check(path: .signal, signalAt: signalAt)
        rereads?.cancel()
        rereads = Task {
            for delay in [10, 40, 150, 400] {
                try await Task.sleep(for: .milliseconds(delay))
                check(path: .signal, signalAt: signalAt)
            }
        }
    }

    private func check(path: Measure.Path, signalAt: Date? = nil) {
        let now = Date()
        do {
            // Ouvrir la surveillance d'abord : un message écrit entre les deux sera signalé.
            watchWrites()
            let last = try database.lastID()
            // La première fois, partir du dernier message. Pareil si la base a été remplacée par une plus courte.
            guard let previous = lastID, previous <= last else {
                lastID = last
                pending = [:]
                return state = .watching
            }
            state = .watching
            pending = pending.filter { now.timeIntervalSince($0.value) < 10 }
            guard last > previous || !pending.isEmpty else { return }
            for row in try database.messages(after: previous, pending: Array(pending.keys)) {
                lastID = max(lastID ?? 0, row.id)
                guard let text = row.text else {
                    if pending[row.id] == nil, row.id > previous { pending[row.id] = now }
                    continue
                }
                pending[row.id] = nil
                guard let code = CodeDetector.detect(in: text) else { continue }
                let notice = CodeNotice(id: "messages-\(row.guid)", code: code, sender: row.sender, source: .messages, receivedAt: row.date)
                onArrival(Arrival(notice: notice, path: path, signalAt: signalAt ?? now))
            }
        } catch {
            state = .failed(error as? MessagesError ?? .unreadable(error.localizedDescription))
        }
    }

    /// Les nouveaux messages arrivent d'abord dans « chat.db-wal ».
    private func watchWrites() {
        guard writes == nil else { return }
        let file = Darwin.open(database.url.path + "-wal", O_EVTONLY)
        guard file >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: file, eventMask: [.write, .extend, .delete, .rename], queue: .main)
        source.setEventHandler { [weak self, weak source] in
            MainActor.assumeIsolated {
                guard let self, let source, !source.isCancelled else { return }
                // Fichier remplacé : la vérification suivante surveillera le nouveau.
                if !source.data.isDisjoint(with: [.delete, .rename]) {
                    source.cancel()
                    self.writes = nil
                }
                self.checkAfterWrite()
            }
        }
        source.setCancelHandler { Darwin.close(file) }
        source.resume()
        writes = source
    }
}
