import Foundation
import ImageIO
import Network
import SQLite3
import Security
import Testing
import Noyau
@testable import Connexions

@MainActor
private func wait(_ seconds: Double = 8, until condition: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return condition()
}

/// Un faux Gmail sur ce Mac : assez d'IMAP pour essayer l'attente, les coupures et le renouvellement.
@MainActor
private final class FakeGmail {
    private(set) var mails: [(uid: Int, date: Date, content: String)] = []
    private(set) var logins = 0
    private(set) var commands: [String] = []
    var refusesLogin = false
    /// Un mail qui arrive pendant la lecture d'un autre.
    var arrivesDuringFetch: String?
    private var idling: [ObjectIdentifier: (connection: NWConnection, tag: String)] = [:]
    private var open: [NWConnection] = []
    private var buffers: [ObjectIdentifier: String] = [:]
    private let listener: NWListener

    init() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        listener = try NWListener(using: parameters)
    }

    func start() async -> MailServer {
        listener.newConnectionHandler = { connection in
            MainActor.assumeIsolated {
                self.open.append(connection)
                connection.start(queue: .main)
                self.send("* OK Gimap ready", to: connection)
                self.receive(connection)
            }
        }
        listener.start(queue: .main)
        _ = await wait { self.listener.port.map { $0.rawValue != 0 } ?? false }
        return MailServer(host: "127.0.0.1", port: listener.port?.rawValue ?? 0, isSecure: false)
    }

    func stop() { listener.cancel(); cut() }

    var idleCount: Int { idling.count }

    func add(_ content: String, ago: TimeInterval = 0, silently: Bool = false) {
        mails.append((100 + mails.count, Date().addingTimeInterval(-ago), content))
        if !silently { for (connection, _) in idling.values { send("* \(mails.count) EXISTS", to: connection) } }
    }

    func cut() {
        open.forEach { $0.cancel() }
        open = []
        idling = [:]
    }

    private func send(_ text: String, to connection: NWConnection) {
        connection.send(content: Data("\(text)\r\n".utf8), completion: .contentProcessed { _ in })
    }

    private func receive(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { data, _, isComplete, error in
            MainActor.assumeIsolated {
                let id = ObjectIdentifier(connection)
                self.buffers[id, default: ""] += String(decoding: data ?? Data(), as: UTF8.self)
                while let end = self.buffers[id]?.firstRange(of: "\r\n") {
                    let line = String(self.buffers[id]![..<end.lowerBound])
                    self.buffers[id]!.removeSubrange(..<end.upperBound)
                    self.handle(line, on: connection)
                }
                if isComplete || error != nil { self.idling[id] = nil } else { self.receive(connection) }
            }
        }
    }

    private func handle(_ line: String, on connection: NWConnection) {
        let id = ObjectIdentifier(connection)
        if line == "DONE" {
            if let tag = idling.removeValue(forKey: id)?.tag { send("\(tag) OK IDLE terminated", to: connection) }
            return
        }
        guard let space = line.firstIndex(of: " ") else { return }
        let tag = String(line[..<space]), command = String(line[line.index(after: space)...])
        commands.append(command)
        if command.hasPrefix("AUTHENTICATE") {
            logins += 1
            send(refusesLogin ? "\(tag) NO [AUTHENTICATIONFAILED] Invalid credentials" : "\(tag) OK Success", to: connection)
        } else if command.hasPrefix("EXAMINE") {
            send("* OK [UIDVALIDITY 1] UIDs valid.\r\n* \(mails.count) EXISTS\r\n* OK [UIDNEXT \(100 + mails.count)] Predicted next UID.\r\n\(tag) OK [READ-ONLY] INBOX selected.", to: connection)
        } else if command == "IDLE" {
            idling[id] = (connection, tag)
            send("+ idling", to: connection)
        } else if command.hasPrefix("UID FETCH") {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "dd-MMM-yyyy HH:mm:ss Z"
            let range = command.split(separator: " ")[2]
            let last = mails.last?.uid ?? 0
            for (index, mail) in mails.enumerated() {
                let isWanted = range.hasSuffix(":*") ? mail.uid >= min(Int(range.dropLast(2))!, last) : range.split(separator: ",").contains("\(mail.uid)")
                guard isWanted else { continue }
                let head = "* \(index + 1) FETCH (UID \(mail.uid) INTERNALDATE \"\(formatter.string(from: mail.date))\""
                send(command.contains("BODY") ? "\(head) BODY[]<0> {\(mail.content.utf8.count)}\r\n\(mail.content))" : "\(head))", to: connection)
            }
            if command.contains("BODY"), let content = arrivesDuringFetch {
                arrivesDuringFetch = nil
                add(content, silently: true)
                send("* \(mails.count) EXISTS", to: connection)
            }
            send("\(tag) OK Success", to: connection)
        }
    }
}

@MainActor
private final class Received {
    var arrivals: [Arrival] = []
    var values: [String] { arrivals.map(\.notice.code.value) }
}

private func mail(_ code: Int) -> String { "From: Exemple <a@exemple.fr>\r\nSubject: Connexion\r\n\r\nVotre code est \(code)." }

@Suite(.serialized) @MainActor struct GmailTests {
    private func watcher(_ server: MailServer, _ received: Received, idleLimit: TimeInterval = 60, renewAfter: TimeInterval = 600,
                         onState: @escaping @MainActor (GmailWatcher.State) -> Void = { _ in }) -> GmailWatcher {
        GmailWatcher(server: server, idleLimit: idleLimit, renewAfter: renewAfter, credentials: { ("moi@exemple.fr", "jeton") },
                     onState: onState, onArrival: { received.arrivals.append($0) })
    }

    @Test func signaleUnMail() async throws {
        let gmail = try FakeGmail(), received = Received()
        let server = await gmail.start()
        gmail.add(mail(111_111))
        let watcher = watcher(server, received)
        watcher.start()
        #expect(await wait { gmail.idleCount == 1 })
        gmail.add(mail(482_913))
        #expect(await wait { received.values == ["482913"] }, "seulement le mail arrivé après le lancement")
        #expect(received.arrivals.first?.path == .signal)
        #expect(received.arrivals.first?.notice.sender == "Exemple")
        #expect(await wait { gmail.idleCount == 1 }, "l'attente reprend")
        #expect(gmail.commands.allSatisfy { !$0.contains("SELECT") && !$0.contains("STORE") && !$0.contains("BODY[]") })
        watcher.stop()
        gmail.stop()
    }

    @Test func arriveePendantUneLecture() async throws {
        let gmail = try FakeGmail(), received = Received()
        let watcher = watcher(await gmail.start(), received)
        watcher.start()
        #expect(await wait { gmail.idleCount == 1 })
        gmail.arrivesDuringFetch = mail(222_222)
        gmail.add(mail(111_111))
        #expect(await wait { received.values == ["111111", "222222"] }, "sans attendre la vérification suivante")
        watcher.stop()
        gmail.stop()
    }

    @Test func coupure() async throws {
        let gmail = try FakeGmail(), received = Received()
        let watcher = watcher(await gmail.start(), received)
        watcher.start()
        #expect(await wait { gmail.idleCount == 1 })
        gmail.cut()
        gmail.add(mail(222_222), ago: 7200)
        gmail.add(mail(482_913))
        #expect(await wait { received.values == ["482913"] }, "le mail reçu pendant la coupure, sans le vieux")
        #expect(received.arrivals.first?.path == .check)
        watcher.reconnect()
        #expect(await wait { gmail.logins == 3 && gmail.idleCount == 1 })
        gmail.add(mail(333_333))
        #expect(await wait { received.values == ["482913", "333333"] }, "ni oubli ni doublon")
        watcher.stop()
        gmail.stop()
    }

    @Test func signalPerdu() async throws {
        let gmail = try FakeGmail(), received = Received()
        let watcher = watcher(await gmail.start(), received, idleLimit: 0.5)
        watcher.start()
        #expect(await wait { gmail.idleCount == 1 })
        gmail.add(mail(482_913), silently: true)
        #expect(await wait { received.values == ["482913"] })
        watcher.stop()
        gmail.stop()
    }

    @Test func renouvellement() async throws {
        let gmail = try FakeGmail(), received = Received()
        let watcher = watcher(await gmail.start(), received, idleLimit: 0.3, renewAfter: 0.5)
        watcher.start()
        #expect(await wait { gmail.logins >= 3 })
        gmail.add(mail(482_913))
        #expect(await wait { received.values == ["482913"] })
        try await Task.sleep(for: .seconds(1))
        #expect(received.values == ["482913"], "une nouvelle connexion ne relit pas le même mail")
        watcher.stop()
        gmail.stop()
    }

    @Test func autorisationRetiree() async throws {
        let gmail = try FakeGmail()
        var state = GmailWatcher.State.stopped
        let watcher = GmailWatcher(server: await gmail.start(), credentials: { throw SignInNeeded(reason: "retirée") }, onState: { state = $0 }, onArrival: { _ in })
        watcher.start()
        #expect(await wait { state == .signInNeeded("retirée") })
        watcher.stop()
        gmail.stop()
    }

    @Test func identificationRefusee() async throws {
        let gmail = try FakeGmail(), received = Received()
        gmail.refusesLogin = true
        var states: [GmailWatcher.State] = []
        let watcher = watcher(await gmail.start(), received) { states.append($0) }
        watcher.start()
        #expect(await wait { gmail.logins == 2 }, "réessaie")
        gmail.refusesLogin = false
        #expect(await wait { states.last == .watching })
        watcher.stop()
        gmail.stop()
    }
}

@Suite(.serialized) @MainActor struct MessagesTests {
    /// Une base comme celle de Messages, réduite aux colonnes lues.
    private final class Base {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).db")
        private var handle: OpaquePointer?

        init() {
            sqlite3_open(url.path, &handle)
            run("PRAGMA journal_mode = WAL")
            run("CREATE TABLE handle (ROWID INTEGER PRIMARY KEY, id TEXT)")
            run("CREATE TABLE message (ROWID INTEGER PRIMARY KEY AUTOINCREMENT, guid TEXT, text TEXT, attributedBody BLOB, handle_id INTEGER, date INTEGER, is_from_me INTEGER)")
            run("INSERT INTO handle VALUES (1, '+33600000000')")
        }

        func run(_ sql: String) { #expect(sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK, "\(String(cString: sqlite3_errmsg(handle)))") }

        func add(_ text: String?, mine: Bool = false) {
            let date = Int64(Date().timeIntervalSinceReferenceDate * 1_000_000_000)
            run("INSERT INTO message (guid, text, handle_id, date, is_from_me) VALUES ('\(UUID())', \(text.map { "'\($0)'" } ?? "NULL"), 1, \(date), \(mine ? 1 : 0))")
        }

        func close() {
            sqlite3_close(handle)
            for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }
        }
    }

    @Test func signaleUnSMS() async {
        let base = Base(), received = Received()
        base.add("Votre code est 111111")
        // Une minute entre deux vérifications : seul le signal de macOS peut répondre à temps.
        let watcher = MessagesWatcher(database: base.url, interval: 60, onState: { _ in }, onArrival: { received.arrivals.append($0) })
        watcher.start()
        base.add("Votre code est 222222", mine: true)
        base.add("Votre code est 482913")
        #expect(await wait { received.values == ["482913"] })
        #expect(received.arrivals.first?.path == .signal)
        #expect(received.arrivals.first?.notice.sender == "+33600000000")
        #expect(received.arrivals.first.map { abs($0.notice.receivedAt.timeIntervalSinceNow) < 10 } == true)
        watcher.stop()
        base.close()
    }

    @Test func texteEcritAprès() async {
        let base = Base(), received = Received()
        let watcher = MessagesWatcher(database: base.url, interval: 0.2, onState: { _ in }, onArrival: { received.arrivals.append($0) })
        watcher.start()
        base.add(nil)
        try? await Task.sleep(for: .seconds(0.6))
        base.run("UPDATE message SET text = 'Votre code est 482913'")
        #expect(await wait { received.values == ["482913"] })
        try? await Task.sleep(for: .seconds(0.6))
        #expect(received.values == ["482913"])
        watcher.stop()
        base.close()
    }

    @Test func baseAbsenteOuInterdite() async throws {
        var state = MessagesWatcher.State.stopped
        let missing = MessagesWatcher(database: URL(filePath: "/tmp/absente-\(UUID()).db"), onState: { state = $0 }, onArrival: { _ in })
        missing.start()
        #expect(state == .failed(.noDatabase))
        missing.stop()

        let base = Base()
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: base.url.path)
        let refused = MessagesWatcher(database: base.url, interval: 0.2, onState: { state = $0 }, onArrival: { _ in })
        refused.start()
        #expect(state == .failed(.notAllowed))
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: base.url.path)
        #expect(await wait { state == .watching }, "reprend dès que l'accès est donné")
        refused.stop()
        base.close()
    }
}

@Suite @MainActor struct GoogleSignInTests {
    @Test func pageInconnue() async throws {
        let signIn = GoogleSignIn()
        let port = try await signIn.listen()
        let (_, response) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(port)/?state=faux&code=x")!)
        #expect((response as? HTTPURLResponse)?.statusCode == 404)
    }

    /// Le retour du navigateur, sans passer par Google.
    private func answer(_ url: URL, _ query: String) {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        func value(_ name: String) -> String { items.first { $0.name == name }!.value! }
        let back = URL(string: "\(value("redirect_uri"))/?state=\(value("state"))&\(query)")!
        Task { _ = try? await URLSession.shared.data(from: back) }
    }

    @Test func accordRefuse() async {
        await #expect(throws: AccessRefused.self) {
            try await GoogleSignIn().run(clientID: "a", clientSecret: "b") { self.answer($0, "error=access_denied") }
        }
    }

    @Test func annulation() async {
        let signIn = GoogleSignIn()
        await #expect(throws: CancellationError.self) {
            try await signIn.run(clientID: "a", clientSecret: "b") { _ in signIn.cancel() }
        }
    }

    @Test func trousseau() throws {
        // Le trousseau de session n'existe pas partout : seulement sur la machine de GitHub.
        guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true" else { return }
        let service = "app.dynamicnotifications.essai"
        try AccountStore.save(GoogleAccount(clientID: "a", clientSecret: "b", email: "c", refreshToken: "d"), service: service)
        #expect(try AccountStore.load(service: service)?.email == "c")
        let key = GoogleKey(id: "1.apps.googleusercontent.com", secret: "s")!
        try AccountStore.saveKey(key, service: service)
        try AccountStore.delete(service: service)
        #expect(try AccountStore.load(service: service) == nil)
        #expect(try AccountStore.loadKey(service: service) == key, "la clé reste après une déconnexion")
        try AccountStore.deleteKey(service: service)
        #expect(try AccountStore.loadKey(service: service) == nil)
    }

    /// Ce qu'une autre version a rangé, comme la 1.0 (10) qui ne notait pas son empreinte.
    @Test func otherVersions() throws {
        guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true" else { return }
        let service = "essai.\(UUID())"
        func leave(_ account: String, _ value: some Encodable) throws {
            let item: [CFString: Any] = try [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account, kSecValueData: JSONEncoder().encode(value)]
            #expect(SecItemAdd(item as CFDictionary, nil) == errSecSuccess)
        }
        #expect(try AccountStore.adopt(service: service) == nil)
        let account = GoogleAccount(clientID: "1-a.apps.googleusercontent.com", clientSecret: "b", email: "c", refreshToken: "d")
        try leave("gmail", account)
        #expect(try AccountStore.load(service: service) == nil)
        AccountStore.forgetOthers(service: service)
        #expect(try AccountStore.adopt(service: service)?.email == "c", "sans copie à soi, l'ancienne n'est pas effacée")
        #expect(try AccountStore.load(service: service)?.email == "c")
        try leave("gmail-0123", account)
        // Une déconnexion efface aussi les copies des autres versions : sinon, l'accès reviendrait au lancement suivant.
        try AccountStore.delete(service: service)
        #expect(try AccountStore.adopt(service: service) == nil)
        #expect(try AccountStore.loadKey(service: service) == account.key)
        try AccountStore.deleteKey(service: service)
    }
}

@Suite struct LogoFinderTests {
    /// Un faux réseau : chaque adresse et ce qu'elle répond. Les autres n'existent pas. Une image inventée commence par « image ».
    private func find(_ domain: String, _ records: [String: [String]] = [:], _ answers: [String: Result<String, Error>] = [:]) async throws -> Logo? {
        try await LogoFinder(records: { records[$0] ?? [] }, download: { url, _ in
            guard let answer = answers[url.absoluteString] else { throw LogoFinder.Failure(isLasting: true) }
            return (Data(try answer.get().utf8), url)
        }, isUsable: { $0.starts(with: Data("image".utf8)) }).find(domain)
    }

    @Test func remonteAuDomainePrincipal() async throws {
        let records = ["default._bimi.exemple.fr": ["v=BIMI1; l=https://exemple.fr/logo.svg"]]
        let answers: [String: Result<String, Error>] = ["https://exemple.fr/logo.svg": .success("logo"), "https://www.exemple.fr/favicon.ico": .success("image")]
        #expect(try await find("mail.exemple.fr", records, answers) == Logo(data: Data("logo".utf8), origin: .brand))
        #expect(try await find("autre.fr", records, answers) == nil)
        #expect(try await find("mail.exemple.fr", records.merging(["default._bimi.mail.exemple.fr": ["v=BIMI1; l="]]) { $1 }, answers) == nil, "un refus arrête la recherche")
    }

    @Test func iconeDuSite() async throws {
        let page = #"<link rel="apple-touch-icon" href="/grande.png"><link rel="icon" href="/petite.png">"#
        let site = Logo(data: Data("image".utf8), origin: .site)
        #expect(try await find("mail.exemple.fr", [:], ["https://www.exemple.fr/": .success(page), "https://www.exemple.fr/grande.png": .success("image")]) == site)
        #expect(try await find("exemple.fr", [:], ["https://www.exemple.fr/": .success(page), "https://www.exemple.fr/grande.png": .success("page d’erreur"),
                                                   "https://www.exemple.fr/petite.png": .success("image")]) == site)
        #expect(try await find("exemple.fr", [:], ["https://exemple.fr/favicon.ico": .success("image")]) == site, "la page est refusée, pas l’icône")
    }

    @Test func pannes() async throws {
        let outage = Result<String, Error>.failure(URLError(.notConnectedToInternet))
        await #expect(throws: URLError.self) { try await find("exemple.fr", [:], ["https://www.exemple.fr/": outage]) }
        #expect(try await find("exemple.fr", [:], ["https://www.exemple.fr/": outage, "https://exemple.fr/favicon.ico": .success("image")]) != nil)
        #expect(try await find("exemple.fr", [:], ["https://www.exemple.fr/": .failure(URLError(.cannotFindHost))]) == nil)
    }

    @Test func imageUtilisable() throws {
        func png(_ side: Int) throws -> Data {
            let context = try #require(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            let data = NSMutableData()
            let destination = try #require(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
            #expect(CGImageDestinationFinalize(destination))
            return data as Data
        }
        #expect(LogoFinder.isUsable(try png(48)))
        #expect(!LogoFinder.isUsable(try png(32)))
        #expect(LogoFinder.isUsable(Data(#"<?xml version="1.0"?><svg xmlns="http://www.w3.org/2000/svg"/>"#.utf8)))
        #expect(!LogoFinder.isUsable(Data("<!doctype html><html><svg></svg></html>".utf8)))
    }

    /// Le vrai DNS et un vrai logo, sur la machine de GitHub seulement.
    @Test func vraiLogo() async throws {
        guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true" else { return }
        let logo = try #require(try await LogoFinder().find("paypal.com"))
        #expect(logo.origin == .brand)
        #expect(String(decoding: logo.data, as: UTF8.self).contains("<svg"))
        // Un site qui ne publie pas de logo pour ses mails.
        #expect(try await LogoFinder().find("swift.org")?.origin == .site)
        #expect(try await LogoFinder().find("absent.exemple.invalid") == nil)
    }
}
