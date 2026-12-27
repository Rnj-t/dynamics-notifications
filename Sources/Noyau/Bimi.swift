import Foundation

/// Le logo qu'une marque publie pour ses mails, dans le DNS de son domaine : https://bimigroup.org
public enum Bimi {
    public enum Answer: Equatable, Sendable { case absent, declined, logo(URL) }

    /// Où chercher, du plus précis au plus général : « mail.exemple.fr », puis « exemple.fr ».
    public static func names(for domain: String) -> [String] {
        let labels = domain.split(separator: ".")
        guard labels.count > 1 else { return [] }
        // Au-delà de quatre niveaux, seuls les derniers comptent.
        let first = max(0, labels.count - 4)
        return (first..<labels.count - 1).map { "default._bimi." + labels[$0...].joined(separator: ".") }
    }

    public static func answer(_ records: [String]) -> Answer {
        for record in records {
            let tags = record.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            guard tags.first?.lowercased() == "v=bimi1" else { continue }
            guard let tag = tags.first(where: { $0.lowercased().hasPrefix("l=") }) else { return .declined }
            let address = tag.dropFirst(2).trimmingCharacters(in: .whitespaces)
            // Un « l= » vide : la marque ne veut pas de logo.
            guard let url = URL(string: address), url.scheme?.lowercased() == "https", url.host?.isEmpty == false else { return .declined }
            return .logo(url)
        }
        return .absent
    }

    /// Un texte du DNS arrive en morceaux, chacun précédé de sa longueur.
    public static func text(_ data: [UInt8]) -> String {
        var result: [UInt8] = [], index = 0
        while index < data.count {
            let end = min(data.count, index + 1 + Int(data[index]))
            result += data[index + 1..<max(index + 1, end)]
            index = end
        }
        return String(decoding: result, as: UTF8.self)
    }
}
