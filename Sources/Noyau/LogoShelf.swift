import Foundation

/// Un logo trouvé, et d'où il vient.
public struct Logo: Codable, Equatable, Sendable {
    /// `brand` : publié par la marque pour ses mails (BIMI). `site` : l'icône de son site.
    public enum Origin: String, Codable, Sendable { case brand, site }

    public let data: Data
    public let origin: Origin

    public init(data: Data, origin: Origin) { (self.data, self.origin) = (data, origin) }
}

/// Le résultat d'une recherche, à garder. Sans logo, il évite de chercher à chaque code.
public struct LogoRecord: Codable, Equatable, Sendable {
    public let logo: Logo?
    public let checkedAt: Date

    public init(logo: Logo?, checkedAt: Date) { (self.logo, self.checkedAt) = (logo, checkedAt) }

    /// À refaire au prochain code : une marque change parfois de logo, ou finit par en publier un.
    public func isStale(at date: Date) -> Bool {
        let age = date.timeIntervalSince(checkedAt)
        return age < 0 || age > (logo == nil ? 30 : 90) * 86_400
    }
}

/// Les logos gardés sur le disque, un fichier par domaine. Ni code, ni message, ni adresse.
public struct LogoShelf: Sendable {
    private let folder: URL

    public init(folder: URL) { self.folder = folder }

    public func read(_ domain: String) -> LogoRecord? {
        guard let file = file(domain), let data = try? Data(contentsOf: file) else { return nil }
        // Illisible : cherché de nouveau, puis remplacé.
        return try? JSONDecoder().decode(LogoRecord.self, from: data)
    }

    public func write(_ record: LogoRecord, for domain: String) throws {
        guard let file = file(domain) else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(record).write(to: file, options: .atomic)
    }

    public func erase() throws {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        try FileManager.default.removeItem(at: folder)
    }

    /// Le domaine vient d'un mail : il ne doit pas pouvoir mener hors du dossier.
    private func file(_ domain: String) -> URL? {
        guard !domain.isEmpty, !domain.hasPrefix("."), domain.utf8.allSatisfy({ (0x61...0x7A).contains($0) || (0x30...0x39).contains($0) || $0 == 0x2D || $0 == 0x2E }) else { return nil }
        return folder.appendingPathComponent(domain + ".json")
    }
}
