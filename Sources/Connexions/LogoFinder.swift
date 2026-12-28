import dnssd
import Foundation
import ImageIO
import Noyau

/// Cherche le logo d'un domaine : celui que la marque publie pour ses mails, sinon l'icône de son site.
public struct LogoFinder: Sendable {
    /// `isLasting` : le serveur a répondu, réessayer tout de suite ne changerait rien.
    struct Failure: Error { var isLasting = false }
    /// L'adresse finale, après les redirections, sert à lire les liens de la page.
    typealias Download = @Sendable (_ url: URL, _ isPage: Bool) async throws -> (data: Data, url: URL)

    /// Les logos des mails font 32 Ko au plus, mais certains débordent.
    static let sizeLimit = 512 * 1024

    private let records: @Sendable (String) async throws -> [String]
    private let download: Download
    private let isUsable: @Sendable (Data) -> Bool

    public init() { self.init(records: TextQuery.records, download: Self.download, isUsable: Self.isUsable) }

    init(records: @escaping @Sendable (String) async throws -> [String], download: @escaping Download, isUsable: @escaping @Sendable (Data) -> Bool) {
        self.records = records
        self.download = download
        self.isUsable = isUsable
    }

    /// `nil` si le domaine n'a pas de logo. Une panne lève une erreur : il faudra réessayer.
    public func find(_ domain: String) async throws -> Logo? {
        for name in Bimi.names(for: domain) {
            switch Bimi.answer(try await records(name)) {
            case .absent: continue
            // La marque refuse d'être représentée : ne pas la contourner avec son site.
            case .declined: return nil
            case .logo(let url): return Logo(data: try await download(url, false).data, origin: .brand)
            }
        }
        return try await siteIcon(domain).map { Logo(data: $0, origin: .site) }
    }

    private func siteIcon(_ domain: String) async throws -> Data? {
        var outage: Error?
        /// `nil` si le serveur refuse ou n'existe pas. Une panne est retenue, au cas où rien d'autre ne marche.
        func attempt(_ url: URL, isPage: Bool) async -> (data: Data, url: URL)? {
            do { return try await download(url, isPage) } catch {
                if !Self.isLasting(error) { outage = error }
                return nil
            }
        }
        for address in SiteIcon.pages(for: domain) {
            // Certains sites refusent leur page aux apps, mais pas leur icône.
            let page = await attempt(address, isPage: true)
            for url in SiteIcon.candidates(in: page.map { String(decoding: $0.data, as: UTF8.self) } ?? "", page: page?.url ?? address) {
                if let icon = await attempt(url, isPage: false)?.data, isUsable(icon) { return icon }
            }
        }
        if let outage { throw outage }
        return nil
    }

    private static func isLasting(_ error: Error) -> Bool {
        if let failure = error as? Failure { return failure.isLasting }
        // Le DNS vient de répondre : ces erreurs-là viennent du site, pas du réseau.
        return switch (error as? URLError)?.code {
        case .cannotFindHost, .cannotConnectToHost, .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid,
             .serverCertificateHasUnknownRoot, .appTransportSecurityRequiresSecureConnection, .httpTooManyRedirects, .badServerResponse, .unsupportedURL: true
        default: false
        }
    }

    /// Une image assez grande, ou un dessin. Un site répond parfois par une page à la place de l'icône.
    static func isUsable(_ data: Data) -> Bool {
        if let source = CGImageSourceCreateWithData(data as CFData, nil) {
            for index in 0..<CGImageSourceGetCount(source) {
                guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
                      let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int else { continue }
                if min(width, height) >= SiteIcon.minimumSide, max(width, height) <= 4096 { return true }
            }
        }
        let start = String(decoding: data.prefix(1024), as: UTF8.self).lowercased()
        return start.contains("<svg") && !start.contains("<html")
    }

    /// Ni cookies, ni cache sur le disque.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 5
        configuration.timeoutIntervalForResource = 10
        configuration.httpCookieStorage = nil
        return URLSession(configuration: configuration)
    }()

    private static func download(_ url: URL, isPage: Bool) async throws -> (data: Data, url: URL) {
        let (bytes, response) = try await session.bytes(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            bytes.task.cancel()
            throw Failure(isLasting: (400..<500).contains(status) && status != 408 && status != 429)
        }
        var data = Data()
        for try await byte in bytes {
            data.append(byte)
            guard data.count > sizeLimit else { continue }
            bytes.task.cancel()
            // Les icônes sont annoncées au début de la page : la suite ne sert pas.
            if isPage { break }
            throw Failure(isLasting: true)
        }
        return (data, response.url ?? url)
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
