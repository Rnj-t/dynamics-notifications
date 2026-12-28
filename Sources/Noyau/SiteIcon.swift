import Foundation

/// L'icône du site d'une marque, quand elle ne publie pas de logo pour ses mails.
public enum SiteIcon {
    /// En dessous, l'icône serait floue : l'initiale est plus nette.
    public static let minimumSide = 48

    /// Les pages d'accueil à essayer. « mail.exemple.fr » mène à « exemple.fr » : un sous-domaine d'envoi n'a souvent pas de site.
    public static func pages(for domain: String) -> [URL] {
        let labels = domain.lowercased().split(separator: ".").map(String.init)
        guard let last = labels.last, labels.count > 1 else { return [] }
        // « exemple.co.uk », « impots.gouv.fr » : l'avant-dernier mot n'est pas une marque.
        let isShared = last.count == 2 && sharedLabels.contains(labels[labels.count - 2])
        let count = isShared ? 3 : 2
        guard labels.count >= count else { return [] }
        let site = labels.suffix(count).joined(separator: ".")
        guard !mailboxes.contains(site) else { return [] }
        return ["https://www.\(site)/", "https://\(site)/"].compactMap(URL.init(string:))
    }

    private static let sharedLabels: Set = ["ac", "asso", "co", "com", "edu", "gob", "gouv", "gov", "net", "or", "org"]
    /// Des boîtes personnelles : leur icône n'est pas celle de l'expéditeur.
    private static let mailboxes: Set = ["gmail.com", "googlemail.com", "hotmail.com", "hotmail.fr", "icloud.com", "live.com", "live.fr", "mac.com", "me.com", "msn.com",
                                         "outlook.com", "outlook.fr", "yahoo.com", "yahoo.fr"]

    /// Les icônes annoncées par la page, de la meilleure à la moins bonne, puis les adresses habituelles.
    public static func candidates(in html: String, page: URL) -> [URL] {
        var found: [(url: URL, score: Int)] = []
        for tag in links(in: html) {
            let kinds = Set((tag["rel"] ?? "").lowercased().split(whereSeparator: \.isWhitespace))
            let isTouch = kinds.contains("apple-touch-icon") || kinds.contains("apple-touch-icon-precomposed")
            guard isTouch || kinds.contains("icon"), let address = tag["href"], let url = URL(string: address, relativeTo: page)?.absoluteURL, isSafe(url) else { continue }
            let side = side(tag["sizes"])
            if let side, side < minimumSide { continue }
            let isVector = tag["type"]?.lowercased() == "image/svg+xml" || url.pathExtension.lowercased() == "svg"
            // L'icône pour iPhone est faite pour remplir une forme : la meilleure ici.
            found.append((url, isTouch ? 10_000 + min(side ?? 180, 1024) : isVector ? 5_000 : min(side ?? 0, 1024)))
        }
        // Un tri qui garde l'ordre de la page en cas d'égalité.
        let sorted = found.enumerated().sorted { ($1.element.score, $0.offset) < ($0.element.score, $1.offset) }.map(\.element.url)
        let usual = ["/apple-touch-icon.png", "/favicon.ico"].compactMap { URL(string: $0, relativeTo: page)?.absoluteURL }
        var seen: Set<URL> = []
        return (sorted.prefix(3) + usual.filter(isSafe)).filter { seen.insert($0).inserted }
    }

    private static func isSafe(_ url: URL) -> Bool { url.scheme?.lowercased() == "https" && url.host?.isEmpty == false }

    /// « 180x180 », ou plusieurs tailles : la plus grande. `nil` si la page ne la dit pas.
    private static func side(_ sizes: String?) -> Int? {
        sizes?.lowercased().split(whereSeparator: \.isWhitespace).compactMap { size in
            let parts = size.split(separator: "x").compactMap { Int($0) }
            return parts.count == 2 ? min(parts[0], parts[1]) : nil
        }.max()
    }

    // MARK: - Le HTML

    /// Les attributs de chaque `<link>`, hors commentaires.
    private static func links(in html: String) -> [[String: String]] {
        let text = Array(html.utf8)
        var result: [[String: String]] = [], index = 0
        func matches(_ word: StaticString, at start: Int) -> Bool {
            guard start + word.utf8CodeUnitCount <= text.count else { return false }
            return (0..<word.utf8CodeUnitCount).allSatisfy { offset in
                let byte = text[start + offset]
                return (0x41...0x5A).contains(byte) ? byte | 0x20 == word.utf8Start[offset] : byte == word.utf8Start[offset]
            }
        }
        while index < text.count {
            guard text[index] == 0x3C else { index += 1; continue }
            if matches("<!--", at: index) {
                index += 4
                while index < text.count, !matches("-->", at: index) { index += 1 }
            } else if matches("<link", at: index), index + 5 < text.count, isSpace(text[index + 5]) {
                index += 5
                result.append(attributes(text, &index))
            } else {
                index += 1
            }
        }
        return result
    }

    private static func attributes(_ text: [UInt8], _ index: inout Int) -> [String: String] {
        var result: [String: String] = [:]
        while index < text.count, text[index] != 0x3E {
            if isSpace(text[index]) || text[index] == 0x2F || text[index] == 0x3D { index += 1; continue }
            let name = read(text, &index) { isSpace($0) || $0 == 0x3D || $0 == 0x3E || $0 == 0x2F }.lowercased()
            while index < text.count, isSpace(text[index]) { index += 1 }
            guard index < text.count, text[index] == 0x3D else { continue }
            index += 1
            while index < text.count, isSpace(text[index]) { index += 1 }
            guard index < text.count else { break }
            let value: String
            if text[index] == 0x22 || text[index] == 0x27 {
                let quote = text[index]
                index += 1
                value = read(text, &index) { $0 == quote }
                index += 1
            } else {
                value = read(text, &index) { isSpace($0) || $0 == 0x3E }
            }
            // Le premier l'emporte, comme dans un navigateur.
            if result[name] == nil { result[name] = value.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "&amp;", with: "&") }
        }
        return result
    }

    private static func read(_ text: [UInt8], _ index: inout Int, until stop: (UInt8) -> Bool) -> String {
        let start = index
        while index < text.count, !stop(text[index]) { index += 1 }
        return String(decoding: text[start..<index], as: UTF8.self)
    }

    private static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || (0x09...0x0D).contains(byte) }

    // MARK: - Dans le rond

    /// La taille de l'icône dans un rond blanc : 1 la laisse remplir le rond, moins ajoute une marge pour ne rien couper.
    /// `nil` si rien ne se verrait sur du blanc. `pixels` : un carré de `side` points, en rouge, vert, bleu et opacité, déjà multipliés par l'opacité.
    public static func scale(pixels: [UInt8], side: Int) -> Double? {
        guard side > 1, pixels.count >= side * side * 4 else { return nil }
        func isVisible(_ x: Int, _ y: Int) -> Bool {
            let start = (y * side + x) * 4, clear = 255 - Int(pixels[start + 3])
            return (0..<3).contains { Int(pixels[start + $0]) + clear < 235 }
        }
        let center = Double(side) / 2
        var reach = 0.0
        for y in 0..<side {
            for x in 0..<side where isVisible(x, y) {
                reach = max(reach, hypot(Double(x) + 0.5 - center, Double(y) + 0.5 - center) / center)
            }
        }
        guard reach > 0 else { return nil }
        // Un fond qui suit tout le bord du rond : le couper ne retire que des coins.
        let points = 72
        let covered = (0..<points).count { point in
            let angle = Double(point) / Double(points) * 2 * Double.pi
            return isVisible(Int(center + cos(angle) * center * 0.94), Int(center + sin(angle) * center * 0.94))
        }
        if covered * 10 >= points * 9 || reach <= 0.86 { return 1 }
        return 0.8 / reach
    }
}
