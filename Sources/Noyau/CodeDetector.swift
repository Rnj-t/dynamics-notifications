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

    /// Huit signes ou plus : il faut plus de place à côté de l'encoche.
    public var isLong: Bool { value.count >= 8 }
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

        // Le format d'Apple et de Google pour les SMS liés à un site : sans ambiguïté.
        if let match = message.firstMatch(of: #/(?m)^@([A-Za-z0-9.\-]+\.[A-Za-z]{2,})(?: [^\n#]*)? #([A-Za-z0-9\-]{4,10})/#) {
            return DetectedCode(value: String(match.2), domain: match.1.lowercased(), validMinutes: validMinutes(in: message))
        }

        // Les adresses contiennent des nombres et le mot « code » : les effacer, sans décaler le reste.
        var characters = Array(message)
        let letters = characters.map(Self.letter)
        blank(&characters, address, letters)
        // « Code promo », « code postal » : ce ne sont pas des codes de connexion.
        blank(&characters, otherCodeBefore, letters)
        blank(&characters, otherCodeAfter, letters)

        let keywords = positions(in: characters, of: keyword, letters)
        guard !keywords.isEmpty else { return nil }

        let isAboutSigningIn = contains(signingIn, in: characters, letters), isSelling = contains(selling, in: characters, letters)
        // Une phrase peut être coupée par un retour à la ligne.
        let flat = characters.map { $0.isNewline ? " " : $0 }
        let precautions = positions(in: flat, of: precaution, letters)
        // Dans une publicité, seul un code entouré de mots de connexion compte, quel que soit son format.
        let signingInSpots = isSelling ? positions(in: flat, of: signingInCode, letters) + precautions : []
        if isSelling, signingInSpots.isEmpty { return nil }
        var best: (score: Int, value: String)?
        var firstNear = 0
        for range in candidates(in: characters, near: keywords) {
            // Un mot ordinaire, comme « code » lui-même : inutile d'aller plus loin.
            guard characters[range].contains(where: \.isNumber) || !characters[range].contains(where: \.isLowercase) else { continue }
            // Nombres et mots-clés arrivent dans l'ordre du texte : ne regarder que les voisins, sinon un long mail prend des secondes.
            while firstNear < keywords.count, keywords[firstNear].upperBound < range.lowerBound - reach { firstNear += 1 }
            let keywords = Array(keywords[firstNear...].prefix { $0.lowerBound <= range.upperBound + reach })
            guard let distance = keywords.compactMap({ gap(from: $0, to: range) }).min(), distance <= reach else { continue }
            let raw = String(characters[range])
            var score = reach - distance
            // Après son mot-clé, et à six chiffres : la forme la plus courante.
            if keywords.contains(where: { $0.upperBound <= range.lowerBound && range.lowerBound - $0.upperBound <= 30 }) { score += 40 }
            let value = clean(raw)
            let isDirect = keywords.contains { introduces($0, range, in: characters) }
            let isAlone = isAlone(range, in: characters)
            // « Voici votre code : » annonce le code : la phrase de connexion peut alors être plus haut.
            let signingInReach = isDirect ? 2 * reach : reach
            if isSelling, !signingInSpots.contains(where: { $0.lowerBound <= range.upperBound + signingInReach && $0.upperBound >= range.lowerBound - signingInReach }) { continue }
            if isDirect || isAlone || value.count == 6 && value.allSatisfy(\.isNumber) { score += 30 }
            if let closest = precautions.compactMap({ gap(from: $0, to: range) }).min(), closest <= 80 { score += 100 - closest }
            if looksLikeYear(value) {
                // « © 2026 » suit souvent un code. Seuls « code : 2026 », ou 2026 seul sur sa ligne après le mot « code », en sont un.
                guard distance <= 6 || isDirect || isAboutSigningIn && isAlone && keywords.contains(where: { $0.upperBound <= range.lowerBound }) else { continue }
                score -= 40
            }
            // « BIENVENUE20 » ressemble à un code : le reste du message dit si c'est une publicité.
            if looksLikePromotion(value), isSelling || !isAboutSigningIn { continue }
            if isUnusual(raw) {
                // Trop long ou écrit en morceaux : peut-être un téléphone ou une référence. Il faut que le message l'annonce.
                guard isAboutSigningIn, isDirect || isAlone else { continue }
            }
            if !value.contains(where: \.isNumber) || value.contains(where: \.isLowercase) {
                // Sans chiffre, ou en minuscules, c'est le plus souvent un mot : il faut que tout le message parle de connexion.
                guard isAboutSigningIn, isDirect || isAlone else { continue }
                // « CONTINUER », seul sur sa ligne, est un bouton. Un code tiré au hasard a peu de voyelles.
                if !value.contains(where: \.isNumber), !isDirect, value.filter({ "AEIOUY".contains($0) }).count * 4 > value.count { continue }
                score -= 30
            }
            // Les vérifications sont lentes : les garder pour les nombres qui peuvent encore l'emporter.
            guard score > best?.score ?? .min, isPlausible(range, in: characters),
                  !isSomethingElse(range, in: characters, keywords: keywords, isAboutSigningIn: isAboutSigningIn) else { continue }
            best = (score, value)
        }
        return best.map { DetectedCode(value: $0.value, validMinutes: validMinutes(in: message)) }
    }

    // MARK: - Nombres possibles

    /// Loin de tout mot-clé, un nombre ne sera pas retenu : inutile de le chercher.
    private static func candidates(in text: [Character], near keywords: [Range<Int>]) -> [Range<Int>] {
        let areas = merged(keywords.map { ($0.lowerBound - reach - 40)..<($0.upperBound + reach + 40) }, in: text)
        return positions(in: text, of: #/\bG-\d{6}\b|\b\d{4,8}(?=\p{Lu}\p{Ll})|\b\d(?:[ \x{A0}\x{202F}\-]\d){3,7}\b|\b\d{2}(?:[ \x{A0}\x{202F}\-]\d{2}){1,3}\b|\b\d{3}(?:[ \x{A0}\x{202F}\-]\d{3}){2}\b|\b\d{3}[ \x{A0}\x{202F}\-]\d{3}\b|\b\d{4}[ \x{A0}\x{202F}\-]\d{4}\b|\b[A-Z0-9]{3,5}-[A-Z0-9]{3,5}\b|\b[A-Z0-9]{4,10}\b|\b[A-Za-z0-9]{4,10}\b/#, within: areas)
    }

    /// Les adresses. Longueurs bornées : une longue suite sans espace prendrait sinon plusieurs secondes.
    private static let address = Clue(["http", "www.", "@"], #/(?i)(?:https?://|www\.)\S+|[^\s@]{1,64}@[^\s@]{1,255}/#)
    private static let otherCodeBefore = Clue(["code"], #/(?i)\bcodes?[ \-](?:de )?(?:promo\w*|postal\w*|réduction|remise|avantage|parrainage|barres?|cadeau|article|client|produit|iban|bic|swift|naf|ape)\b/#)
    private static let otherCodeAfter = Clue(["code"], #/(?i)\b(?:promo\w*|discount|coupon|voucher|referral|gift|zip|postal|post|area|qr|bar|source|dress|country|error) codes?\b/#)
    private static let keyword = Clue(["code", "otp", "pin", "digo", "codice", "unique", "one", "2fa"], #/(?i)\b(?:\p{L}*codes?|otp|pin|código|codice|usage unique|one[ \-]time|2fa)\b/#)

    /// Le message parle bien de se connecter ou de confirmer son identité.
    private static let signingIn = Clue(["rifi", "connexion", "connect", "log", "sign", "curit", "confirm", "authenti", "identi", "unique", "one", "otp", "2fa"], #/(?i)v[ée]rifi|connexion|connect(?:er|ez)\b|log[ \-]?in\b|sign[ \-]?in\b|sécurité|security|confirm|authenti|identi(?:té|ty|fi)|usage unique|one[ \-]time|\b(?:otp|2fa)\b/#)
    private static let selling = Clue(["%", "promo", "offre", "offer", "duction", "remise", "livraison", "shipping", "panier", "checkout", "soldes", "discount"], #/(?i)\d ?%|\bpromo|\boffres?\b|\boffer|réduction|\bremise|livraison (?:offerte|gratuite)|free shipping|\bpanier|\bcheckout|\bsoldes\b|\bdiscount/#)

    /// Plus de huit signes, ou un découpage inhabituel : « 48 29 13 », « 4 8 2 9 1 3 », « 482 913 756 ».
    private static func isUnusual(_ raw: String) -> Bool {
        let pieces = raw.split { !$0.isNumber && !$0.isLetter }
        return pieces.count > 2 || pieces.count == 2 && pieces[0].count < 3 && raw.first != "G" || pieces.reduce(0) { $0 + $1.count } > 8
    }

    /// Plus strict que `signingIn` : « connectez-vous » et « paiement sécurisé » se lisent aussi dans les publicités.
    private static let signingInCode = Clue(["code", "unique", "one", "connecter", "connexion", "sign", "log", "rifi", "identi", "otp", "2fa", "verify your"], #/(?i)codes? (?:d['’]|de |à )(?:v[ée]rif|s[ée]curité|connexion|confirmation|validation|authenti|identi|accès|usage unique)|(?:verification|security|log[ \-]?in|sign[ \-]?in|confirmation|authentication|access|one[ \-]time) (?:pass)?code|usage unique|one[ \-]time|(?:vous|te) connecter|finaliser (?:votre|ta) connexion|to (?:sign|log) ?in|v[ée]rifier (?:votre|ton)|verify your|(?:votre|ton|your) identi|\b(?:otp|2fa)\b/#)

    /// Ce qui accompagne un vrai code : sa durée en minutes, « pas à l'origine », « ne pas partager ».
    private static let precaution = Clue(["min", "origine", "demand", "request", "partag", "communiqu", "transmet", "divulgu", "share", "fait cette"], #/(?i)(?:valable|valide|valid|expir\p{L}*)[^.\n]{0,30}?\d{1,2} ?min|pas (?:à l['’]origine|demandé|fait cette demande)|(?:didn['’]t|did not|not) request|ne (?:le |la )?(?:partagez|communiquez|transmettez|divulguez)|ne (?:pas|jamais) (?:le )?(?:partager|communiquer|transmettre|divulguer)|(?:do not|don['’]t|never) share/#)

    /// « code est », « code: », « code de vérification : » : le mot annonce le code.
    private static func introduces(_ keyword: Range<Int>, _ range: Range<Int>, in text: [Character]) -> Bool {
        guard keyword.upperBound <= range.lowerBound, range.lowerBound - keyword.upperBound <= 40 else { return false }
        // Un simple regard sur la fin évite presque toujours la recherche, qui est lente.
        guard let end = text[keyword.upperBound..<range.lowerBound].last(where: { !$0.isWhitespace }), ":tTsS".contains(end) else { return false }
        return String(text[keyword.upperBound..<range.lowerBound]).wholeMatch(of: #/(?i)[^.!?\n]{0,30}(?:\best|\bis|\blautet|:)\s*/#) != nil
    }

    private static func isAlone(_ range: Range<Int>, in text: [Character]) -> Bool {
        // S'arrêter au premier signe : lire toute la ligne à chaque nombre prendrait des secondes sur un long mail.
        let before = text[..<range.lowerBound].last { !$0.isWhitespace || $0.isNewline }
        let after = text[range.upperBound...].first { !$0.isWhitespace || $0.isNewline }
        return before?.isNewline != false && after?.isNewline != false
    }

    /// Un mot suivi de quelques chiffres.
    private static func looksLikePromotion(_ value: String) -> Bool {
        value.wholeMatch(of: #/[A-Z]{4,}\d{1,4}|[A-Z]{3,}20\d\d/#) != nil
    }

    private static func isPlausible(_ range: Range<Int>, in text: [Character]) -> Bool {
        let raw = text[range]
        // Un mot ordinaire n'est pas un code. En majuscules, `detect` tranche.
        guard raw.contains(where: \.isNumber) || raw.count >= 5 && raw.allSatisfy({ $0.isUppercase || $0 == "-" }) else { return false }
        // « 10h30 » est une heure.
        if String(raw).wholeMatch(of: #/(?i)\d{1,2}h\d{2}/#) != nil { return false }
        let before = String(text[max(0, range.lowerBound - 3)..<range.lowerBound])
        let after = String(text[range.upperBound..<min(text.count, range.upperBound + 8)])
        // Un morceau de numéro de téléphone, de montant, de date ou de référence plus longue.
        if before.firstMatch(of: #/(?:\d[ .,:/\-\x{A0}\x{202F}]|[+/€$£_]|[€$£] )$/#) != nil { return false }
        if after.firstMatch(of: #/^(?:[.,:/\-]\d|[ \x{A0}\x{202F}]\d{2,3}\b|[_%/])/#) != nil { return false }
        if after.firstMatch(of: #/(?i)^[ \x{A0}\x{202F}]?(?:€|\$|£|%|eur\b|euros?\b|usd\b|chf\b|km\b|kg\b)/#) != nil { return false }
        return true
    }

    /// Le mot qui précède dit parfois qu'il s'agit d'autre chose, sauf si « code » vient après lui.
    private static func isSomethingElse(_ range: Range<Int>, in text: [Character], keywords: [Range<Int>], isAboutSigningIn: Bool) -> Bool {
        let start = max(0, range.lowerBound - 32)
        let before = String(text[start..<range.lowerBound])
        let others = positions(in: before, of: #/(?i)\b(?:commande|order|facture|invoice|réf(?:érence)?|ref(?:erence)?|dossier|ticket|colis|suivi|tracking|terminant par|finissant par|ending in|ending with|carte|card|compte|account|téléphone|tél|tel|phone|appelez|appeler|call|stop(?: au)?|depuis|copyright)\b|n°|©/#)
        guard let last = others.last else { return false }
        // « vous connecter à votre compte Exemple », puis le code seul sur sa ligne : ce n'est pas un numéro de compte.
        let characters = Array(before), word = String(characters[last]), between = String(characters[last.upperBound...])
        if isAboutSigningIn, isAlone(range, in: text), keywords.contains(where: { $0.upperBound <= range.lowerBound }),
           word.wholeMatch(of: #/(?i)compte|account|téléphone|phone|carte|card|depuis/#) != nil, between.contains(where: \.isLetter),
           between.firstMatch(of: #/(?i)\b(?:client|num[ée]ro|number|no)\b|:/#) == nil { return false }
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

    /// Au-delà d'une heure, la durée est ignorée : le code encombrerait l'écran.
    private static func validMinutes(in text: String) -> Int? {
        if let match = text.firstMatch(of: #/(?i)\b(\d{1,2})[ \x{A0}\x{202F}]?(?:minutes?|mins?|mn)\b/#),
           let minutes = Int(match.1), (1...60).contains(minutes) { return minutes }
        let hour = #/(?i)\b(?:dans|pendant|durant|valable|valide|expir\p{L}*|in|for|within|valid)\b[^.\n]{0,25}?\b(?:1|une|one|an)[ \x{A0}\x{202F}]?(?:heure|hour|h)\b(?! ?\d)/#
        return text.firstMatch(of: hour) == nil ? nil : 60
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

    // MARK: - Recherche rapide

    /// Une recherche lente, et les lettres sans accent dont l'une figure toujours dans ce qu'elle trouve.
    private struct Clue<Output> {
        let anchors: [[UInt8]]
        let regex: Regex<Output>

        init(_ anchors: [String], _ regex: Regex<Output>) {
            self.anchors = anchors.map { Array($0.utf8) }
            self.regex = regex
        }
    }

    /// Plus long que tout ce que les recherches trouvent, hors adresses, qui s'arrêtent à un espace.
    private static let margin = 60

    /// La lettre en minuscule, ou 0 hors de l'alphabet anglais : se compare bien plus vite qu'un caractère.
    private static func letter(_ character: Character) -> UInt8 {
        guard let byte = character.asciiValue else { return 0 }
        return (0x41...0x5A).contains(byte) ? byte | 0x20 : byte
    }

    /// Les passages à lire : autour de chaque repère, élargis jusqu'à un espace pour ne couper aucun mot.
    private static func areas(of anchors: [[UInt8]], in text: [Character], _ letters: [UInt8]) -> [Range<Int>] {
        var found: [Range<Int>] = []
        for index in letters.indices where anchors.contains(where: { $0[0] == letters[index] && letters[index...].starts(with: $0) }) {
            found.append((index - margin)..<(index + margin))
        }
        return merged(found, in: text)
    }

    /// Les passages arrivent dans l'ordre du texte.
    private static func merged(_ areas: [Range<Int>], in text: [Character]) -> [Range<Int>] {
        var result: [Range<Int>] = []
        for area in areas {
            if let last = result.last, area.upperBound <= last.upperBound { continue }
            var start = max(0, area.lowerBound), end = min(text.count, area.upperBound)
            while end < text.count, !text[end].isWhitespace { end += 1 }
            if let last = result.last, start <= last.upperBound {
                result[result.count - 1] = last.lowerBound..<end
            } else {
                while start > (result.last?.upperBound ?? 0), !text[start - 1].isWhitespace { start -= 1 }
                result.append(start..<end)
            }
        }
        return result
    }

    private static func positions<Output>(in text: [Character], of regex: Regex<Output>, within areas: [Range<Int>]) -> [Range<Int>] {
        areas.flatMap { area in
            positions(in: String(text[area]), of: regex).map { ($0.lowerBound + area.lowerBound)..<($0.upperBound + area.lowerBound) }
        }
    }

    private static func positions<Output>(in text: [Character], of clue: Clue<Output>, _ letters: [UInt8]) -> [Range<Int>] {
        positions(in: text, of: clue.regex, within: areas(of: clue.anchors, in: text, letters))
    }

    private static func contains<Output>(_ clue: Clue<Output>, in text: [Character], _ letters: [UInt8]) -> Bool {
        areas(of: clue.anchors, in: text, letters).contains { String(text[$0]).firstMatch(of: clue.regex) != nil }
    }

    /// Efface sans décaler le reste.
    private static func blank<Output>(_ text: inout [Character], _ clue: Clue<Output>, _ letters: [UInt8]) {
        for range in positions(in: text, of: clue, letters) {
            for index in range { text[index] = " " }
        }
    }
}
