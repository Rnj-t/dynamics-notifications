import Foundation

public struct DetectedCode: Equatable, Sendable {
    /// Ce qu'il faut coller : sans espace ni tiret de présentation entre les chiffres.
    public let value: String
    /// Le site auquel le code est lié, si le message le dit (« @exemple.fr #123456 »).
    public let domain: String?
    public let validMinutes: Int?

    public init(value: String, domain: String? = nil, validMinutes: Int? = nil) {
        self.value = value
        self.domain = domain
        self.validMinutes = validMinutes
    }

    /// Pour l'affichage : « 482 913 » se relit mieux que « 482913 ».
    public var display: String {
        guard value.allSatisfy(\.isNumber), value.count == 6 || value.count == 8 else { return value }
        return "\(value.prefix(value.count / 2)) \(value.suffix(value.count / 2))"
    }
}

/// Trouve un code de connexion dans un message. Dans le doute, ne rien montrer :
/// un faux code dans l'encoche gêne plus qu'un code à aller lire soi-même.
public enum CodeDetector {
    /// Un mot-clé plus loin que cela ne parle sans doute pas de ce nombre.
    private static let reach = 120
    /// Un long mail n'a pas à être lu en entier : le code est au début.
    private static let longest = 20_000

    public static func detect(in message: String) -> DetectedCode? {
        let message = String(message.prefix(longest))
        let minutes = validMinutes(in: message)

        // Le format d'Apple et de Google pour les SMS liés à un site : sans ambiguïté.
        if let match = message.firstMatch(of: #/(?m)^@([A-Za-z0-9.\-]+\.[A-Za-z]{2,})(?: [^\n#]*)? #([A-Za-z0-9\-]{4,10})/#) {
            return DetectedCode(value: String(match.2), domain: match.1.lowercased(), validMinutes: minutes)
        }

        // Les adresses contiennent des nombres et le mot « code » : les effacer, sans décaler le reste.
        // Longueurs bornées : une longue suite sans espace prendrait sinon plusieurs secondes.
        var text = blank(message, #/(?i)(?:https?://|www\.)\S+|[^\s@]{1,64}@[^\s@]{1,255}/#)
        // « Code promo », « code postal » : ce ne sont pas des codes de connexion.
        text = blank(text, #/(?i)\bcodes?[ \-](?:de )?(?:promo\w*|postal\w*|réduction|remise|avantage|parrainage|barres?|cadeau|article|client|produit|iban|bic|swift|naf|ape)\b/#)
        text = blank(text, #/(?i)\b(?:promo\w*|discount|coupon|voucher|referral|gift|zip|postal|post|area|qr|bar|source|dress|country|error) codes?\b/#)

        let characters = Array(text)
        let keywords = positions(in: text, of: #/(?i)\b(?:\p{L}*codes?|otp|pin|código|codice|usage unique|one[ \-]time|2fa)\b/#)
        guard !keywords.isEmpty else { return nil }

        var best: (score: Int, value: String)?
        var firstNear = 0
        for range in candidates(in: text) {
            // Nombres et mots-clés arrivent dans l'ordre du texte : ne regarder que les voisins, sinon un long mail prend des secondes.
            while firstNear < keywords.count, keywords[firstNear].upperBound < range.lowerBound - reach { firstNear += 1 }
            let keywords = Array(keywords[firstNear...].prefix { $0.lowerBound <= range.upperBound + reach })
            guard let distance = keywords.compactMap({ gap(from: $0, to: range) }).min(), distance <= reach else { continue }
            let raw = String(characters[range])
            var score = reach - distance
            // Après son mot-clé, et à six chiffres : la forme la plus courante.
            if keywords.contains(where: { $0.upperBound <= range.lowerBound && range.lowerBound - $0.upperBound <= 30 }) { score += 40 }
            let value = clean(raw)
            if value.count == 6, value.allSatisfy(\.isNumber) { score += 30 }
            if looksLikeYear(value) {
                // « © 2026 » suit souvent un code. Seul « code : 2026 » en est un.
                guard distance <= 6 else { continue }
                score -= 40
            }
            // Les vérifications sont lentes : les garder pour les nombres qui peuvent encore l'emporter.
            guard score > best?.score ?? .min, isPlausible(range, in: characters),
                  !isSomethingElse(range, in: characters, keywords: keywords) else { continue }
            best = (score, value)
        }
        return best.map { DetectedCode(value: $0.value, validMinutes: minutes) }
    }

    // MARK: - Nombres possibles

    private static func candidates(in text: String) -> [Range<Int>] {
        positions(in: text, of: #/\bG-\d{6}\b|\b\d{3}[ \x{A0}\x{202F}\-]\d{3}\b|\b\d{4}[ \x{A0}\x{202F}\-]\d{4}\b|\b[A-Z0-9]{3,4}-[A-Z0-9]{3,4}\b|\b[A-Z0-9]{4,8}\b/#)
    }

    private static func isPlausible(_ range: Range<Int>, in text: [Character]) -> Bool {
        let raw = text[range]
        guard raw.contains(where: \.isNumber) else { return false }
        let before = String(text[max(0, range.lowerBound - 3)..<range.lowerBound])
        let after = String(text[range.upperBound..<min(text.count, range.upperBound + 8)])
        // Un morceau de numéro de téléphone, de montant, de date ou de référence plus longue.
        if before.firstMatch(of: #/(?:\d[ .,:/\-\x{A0}\x{202F}]|[+/€$£_]|[€$£] )$/#) != nil { return false }
        if after.firstMatch(of: #/^(?:[.,:/\-]\d|[ \x{A0}\x{202F}]\d{2,3}\b|[_%/])/#) != nil { return false }
        if after.firstMatch(of: #/(?i)^[ \x{A0}\x{202F}]?(?:€|\$|£|%|eur\b|euros?\b|usd\b|chf\b|km\b|kg\b)/#) != nil { return false }
        return true
    }

    /// Le mot qui précède dit parfois qu'il s'agit d'autre chose, sauf si « code » vient après lui.
    private static func isSomethingElse(_ range: Range<Int>, in text: [Character], keywords: [Range<Int>]) -> Bool {
        let start = max(0, range.lowerBound - 32)
        let before = String(text[start..<range.lowerBound])
        let others = positions(in: before, of: #/(?i)\b(?:commande|order|facture|invoice|réf(?:érence)?|ref(?:erence)?|dossier|ticket|colis|suivi|tracking|terminant par|finissant par|ending in|ending with|carte|card|compte|account|téléphone|tél|tel|phone|appelez|appeler|call|stop(?: au)?|depuis|copyright)\b|n°|©/#)
        guard let last = others.last else { return false }
        return !keywords.contains { $0.lowerBound >= start + last.upperBound && $0.upperBound <= range.lowerBound }
    }

    private static func clean(_ raw: String) -> String {
        if raw.hasPrefix("G-") { return String(raw.dropFirst(2)) }
        let compact = raw.filter { $0.isNumber || $0.isLetter }
        // Entre des lettres, le tiret fait souvent partie du code : « ABC-123 » se colle tel quel.
        return compact.allSatisfy(\.isNumber) ? compact : raw
    }

    private static func looksLikeYear(_ value: String) -> Bool {
        value.count == 4 && Int(value).map { (1900...2099).contains($0) } == true
    }

    private static func validMinutes(in text: String) -> Int? {
        guard let match = text.firstMatch(of: #/(?i)\b(\d{1,2})[ \x{A0}\x{202F}]?(?:minutes?|mins?|mn)\b/#),
              let minutes = Int(match.1), (1...60).contains(minutes) else { return nil }
        return minutes
    }

    // MARK: - Positions

    /// Des positions en nombre de caractères, pour mesurer des distances.
    private static func positions<Output>(in text: String, of regex: Regex<Output>) -> [Range<Int>] {
        var result: [Range<Int>] = []
        var index = text.startIndex, offset = 0
        for match in text.matches(of: regex) {
            let start = offset + text.distance(from: index, to: match.range.lowerBound)
            let end = start + text.distance(from: match.range.lowerBound, to: match.range.upperBound)
            result.append(start..<end)
            index = match.range.upperBound
            offset = end
        }
        return result
    }

    private static func gap(from keyword: Range<Int>, to candidate: Range<Int>) -> Int? {
        if keyword.upperBound <= candidate.lowerBound { return candidate.lowerBound - keyword.upperBound }
        if candidate.upperBound <= keyword.lowerBound { return keyword.lowerBound - candidate.upperBound }
        return nil
    }

    private static func blank<Output>(_ text: String, _ regex: Regex<Output>) -> String {
        text.replacing(regex) { String(repeating: " ", count: text.distance(from: $0.range.lowerBound, to: $0.range.upperBound)) }
    }
}
