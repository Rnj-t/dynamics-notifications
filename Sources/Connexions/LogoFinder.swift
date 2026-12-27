import dnssd
import Foundation
import Noyau

/// Cherche le logo publié par un domaine : le DNS, puis le serveur où la marque l'a mis.
public struct LogoFinder: Sendable {
    struct Failure: Error {}

    /// Les logos des mails font 32 Ko au plus, mais certains débordent.
    static let sizeLimit = 512 * 1024

    private let records: @Sendable (String) async throws -> [String]
    private let download: @Sendable (URL) async throws -> Data

    public init() { self.init(records: TextQuery.records, download: Self.download) }

    init(records: @escaping @Sendable (String) async throws -> [String], download: @escaping @Sendable (URL) async throws -> Data) {
        self.records = records
        self.download = download
    }

    /// `nil` si le domaine ne publie pas de logo. Une panne lève une erreur : il faudra réessayer.
    public func find(_ domain: String) async throws -> Data? {
        for name in Bimi.names(for: domain) {
            switch Bimi.answer(try await records(name)) {
            case .absent: continue
            case .declined: return nil
            case .logo(let url): return try await download(url)
            }
        }
        return nil
    }

    /// Ni cookies, ni cache sur le disque.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 5
        configuration.timeoutIntervalForResource = 10
        configuration.httpCookieStorage = nil
        return URLSession(configuration: configuration)
    }()

    private static func download(_ url: URL) async throws -> Data {
        let (bytes, response) = try await session.bytes(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure() }
        var data = Data()
        for try await byte in bytes {
            data.append(byte)
            if data.count > sizeLimit { throw Failure() }
        }
        return data
    }
}

/// Une question au DNS, avec les réglages réseau du Mac. Tout se passe sur `queue`.
private final class TextQuery: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.dynamicnotifications.dns")
    private var service: DNSServiceRef?
    private var found: [String] = []
    private var continuation: CheckedContinuation<[String], Error>?

    static func records(_ name: String) async throws -> [String] { try await TextQuery().run(name) }

    private func run(_ name: String) async throws -> [String] {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                self.continuation = continuation
                self.start(name)
                // Garde aussi l'objet en vie jusqu'à la réponse.
                self.queue.asyncAfter(deadline: .now() + 3) { self.finish(.failure(LogoFinder.Failure())) }
            }
        }
    }

    private func start(_ name: String) {
        let receive: DNSServiceQueryRecordReply = { _, flags, _, error, _, type, _, length, data, _, context in
            guard let context else { return }
            let query = Unmanaged<TextQuery>.fromOpaque(context).takeUnretainedValue()
            let bytes = data.map { [UInt8](UnsafeRawBufferPointer(start: $0, count: Int(length))) } ?? []
            query.receive(error: Int(error), type: Int(type), bytes: bytes, isLast: Int(flags) & Int(kDNSServiceFlagsMoreComing) == 0)
        }
        // Avec ce drapeau, une absence est signalée tout de suite au lieu d'être attendue.
        let error = DNSServiceQueryRecord(&service, DNSServiceFlags(kDNSServiceFlagsReturnIntermediates), 0, name, UInt16(kDNSServiceType_TXT),
                                          UInt16(kDNSServiceClass_IN), receive, Unmanaged.passUnretained(self).toOpaque())
        guard Int(error) == Int(kDNSServiceErr_NoError), let service,
              Int(DNSServiceSetDispatchQueue(service, queue)) == Int(kDNSServiceErr_NoError) else { return finish(.failure(LogoFinder.Failure())) }
    }

    private func receive(error: Int, type: Int, bytes: [UInt8], isLast: Bool) {
        if error == Int(kDNSServiceErr_NoSuchRecord) || error == Int(kDNSServiceErr_NoSuchName) { return finish(.success(found)) }
        guard error == Int(kDNSServiceErr_NoError) else { return finish(.failure(LogoFinder.Failure())) }
        // Un alias arrive avant le texte vers lequel il mène.
        guard type == Int(kDNSServiceType_TXT) else { return }
        found.append(Bimi.text(bytes))
        if isLast { finish(.success(found)) }
    }

    private func finish(_ result: Result<[String], Error>) {
        guard let continuation else { return }
        self.continuation = nil
        if let service { DNSServiceRefDeallocate(service) }
        service = nil
        continuation.resume(with: result)
    }
}
