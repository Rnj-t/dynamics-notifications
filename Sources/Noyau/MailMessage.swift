import Foundation

/// Lit un mail brut : expéditeur, objet et texte. Un mail coupé avant la fin se lit quand même.
public struct MailMessage: Equatable, Sendable {
    public let sender: String
    /// Le domaine de l'adresse, seulement si Gmail l'a authentifié : un faux mail ne doit pas s'afficher avec le vrai logo.
    public let senderDomain: String?
    public let subject: String
    /// Les versions du texte, la plus simple d'abord : « texte seul », puis HTML converti.
    public let bodies: [String]

    public init(_ data: Data) {
        let (headers, body) = Self.split([UInt8](data)[...])
        subject = Self.decodeWords(headers["subject"] ?? "")
        sender = Self.senderName(headers["from"] ?? "")
        senderDomain = Self.authenticatedDomain(from: headers["from"] ?? "", results: headers["authentication-results"] ?? "")
        var plain: [String] = [], html: [String] = []
        Self.walk(headers: headers, body: body, depth: 0, plain: &plain, html: &html)
        bodies = [plain.joined(separator: "\n"), html.map(Self.strip).joined(separator: "\n")]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// L'objet compte : beaucoup de services y mettent le code.
    public func detectCode() -> DetectedCode? {
        for body in bodies {
            if let code = CodeDetector.detect(in: subject + "\n\n" + body) { return code }
        }
        return CodeDetector.detect(in: subject)
    }

    // MARK: - Structure

    private static func split(_ bytes: ArraySlice<UInt8>) -> ([String: String], ArraySlice<UInt8>) {
        var headers: [String: String] = [:]
        var current: (name: String, value: String)?
        func close() {
            if let current, headers[current.name] == nil { headers[current.name] = current.value }
            current = nil
        }
        var index = bytes.startIndex
        while index < bytes.endIndex {
            let line = Self.line(in: bytes, at: &index)
            if line.isEmpty { break }
            let text = String(decoding: line, as: UTF8.self)
            if let first = line.first, first == 0x20 || first == 0x09 {
                current?.value += " " + text.trimmingCharacters(in: .whitespaces)
            } else {
                close()
                guard let colon = text.firstIndex(of: ":") else { continue }
                current = (text[..<colon].lowercased(), text[text.index(after: colon)...].trimmingCharacters(in: .whitespaces))
            }
        }
        close()
        return (headers, bytes[index...])
    }

    private static func line(in bytes: ArraySlice<UInt8>, at index: inout Int) -> ArraySlice<UInt8> {
        let end = bytes[index...].firstIndex(of: 0x0A) ?? bytes.endIndex
        var line = bytes[index..<end]
        if line.last == 0x0D { line.removeLast() }
        index = min(end + 1, bytes.endIndex)
        return line
    }

    private static func walk(headers: [String: String], body: ArraySlice<UInt8>, depth: Int, plain: inout [String], html: inout [String]) {
        guard depth < 8, headers["content-disposition"]?.lowercased().hasPrefix("attachment") != true else { return }
        let contentType = headers["content-type"] ?? "text/plain"
        let kind = contentType.prefix { $0 != ";" }.trimmingCharacters(in: .whitespaces).lowercased()
        if kind.hasPrefix("multipart/"), let boundary = parameter("boundary", in: contentType) {
            for part in parts(of: body, boundary: boundary) {
                let (inner, content) = split(part)
                walk(headers: inner, body: content, depth: depth + 1, plain: &plain, html: &html)
            }
        } else if kind == "text/plain" || kind == "text/html" {
            let bytes = decode(body, encoding: headers["content-transfer-encoding"] ?? "")
            let text = string(bytes, charset: parameter("charset", in: contentType) ?? "utf-8")
            if kind == "text/html" { html.append(text) } else { plain.append(text) }
        }
    }

    private static func parts(of body: ArraySlice<UInt8>, boundary: String) -> [ArraySlice<UInt8>] {
        let marker = Array("--\(boundary)".utf8)
        var result: [ArraySlice<UInt8>] = []
        var start: Int?
        var index = body.startIndex
        while index < body.endIndex {
            let lineStart = index
            let line = Self.line(in: body, at: &index)
            guard line.starts(with: marker) else { continue }
            let rest = line.dropFirst(marker.count)
            let isEnd = rest.starts(with: [0x2D, 0x2D])
            // Un autre séparateur peut commencer pareil : après le nôtre, seuls des espaces sont permis.
            guard isEnd || rest.allSatisfy({ $0 == 0x20 || $0 == 0x09 }) else { continue }
            if let start { result.append(body[start..<lineStart]) }
            start = isEnd ? nil : index
            if isEnd { break }
        }
        // Mail coupé : garder le début de la dernière partie.
        if let start { result.append(body[start...]) }
        return result
    }

    private static func parameter(_ name: String, in header: String) -> String? {
        guard let regex = try? Regex("(?i);\\s*\(name)\\s*=\\s*(?:\"([^\"]*)\"|([^;\\s]+))"),
              let match = header.firstMatch(of: regex) else { return nil }
        return (match.output[1].substring ?? match.output[2].substring).map(String.init)
    }

    // MARK: - Décodage

    private static func decode(_ bytes: ArraySlice<UInt8>, encoding: String) -> [UInt8] {
        switch encoding.trimmingCharacters(in: .whitespaces).lowercased() {
        case "base64": return base64(bytes)
        case "quoted-printable": return quotedPrintable(bytes)
        default: return Array(bytes)
        }
    }

    private static func base64(_ bytes: ArraySlice<UInt8>) -> [UInt8] {
        var clean = bytes.filter { (0x30...0x39).contains($0) || (0x41...0x5A).contains($0) || (0x61...0x7A).contains($0) || $0 == 0x2B || $0 == 0x2F }
        // Sans remplissage, ou coupé : compléter ce qui peut l'être.
        if clean.count % 4 == 1 { clean.removeLast() }
        while clean.count % 4 != 0 { clean.append(0x3D) }
        return Data(base64Encoded: Data(clean)).map { [UInt8]($0) } ?? []
    }

    private static func quotedPrintable(_ bytes: ArraySlice<UInt8>, underscoreIsSpace: Bool = false) -> [UInt8] {
        let bytes = Array(bytes)
        var result: [UInt8] = []
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if byte == 0x3D {
                if index + 1 < bytes.count, bytes[index + 1] == 0x0A { index += 2; continue }
                if index + 2 < bytes.count {
                    if bytes[index + 1] == 0x0D, bytes[index + 2] == 0x0A { index += 3; continue }
                    if let value = UInt8(String(decoding: bytes[index + 1...index + 2], as: UTF8.self), radix: 16) {
                        result.append(value)
                        index += 3
                        continue
                    }
                }
            }
            result.append(underscoreIsSpace && byte == 0x5F ? 0x20 : byte)
            index += 1
        }
        return result
    }

    private static func string(_ bytes: [UInt8], charset: String) -> String {
        let encoding: String.Encoding? = switch charset.lowercased() {
        case "iso-8859-1", "latin1", "windows-1252", "cp1252", "iso-8859-15": .windowsCP1252
        case "iso-8859-2": .isoLatin2
        case "utf-16": .utf16
        default: nil
        }
        // L'UTF-8 passe par ici aussi : un caractère coupé en deux ne doit pas faire perdre tout le texte.
        return encoding.flatMap { String(data: Data(bytes), encoding: $0) } ?? String(decoding: bytes, as: UTF8.self)
    }

    /// « =?utf-8?Q?Votre_code?= » : les en-têtes accentués.
    static func decodeWords(_ text: String) -> String {
        var result = "", index = text.startIndex
        var pending: (charset: String, bytes: [UInt8])?
        func flush() {
            if let pending { result += string(pending.bytes, charset: pending.charset) }
            pending = nil
        }
        for match in text.matches(of: #/=\?([^?*\s]+)(?:\*[^?\s]*)?\?([BbQq])\?([^?]*)\?=/#) {
            let between = text[index..<match.range.lowerBound]
            // Entre deux mots encodés, l'espace ne compte pas, et un caractère peut être à cheval sur les deux.
            if pending == nil || !between.allSatisfy(\.isWhitespace) { flush(); result += between }
            let raw = Array(match.3.utf8)[...]
            let bytes = match.2.lowercased() == "b" ? base64(raw) : quotedPrintable(raw, underscoreIsSpace: true)
            let charset = match.1.lowercased()
            if pending?.charset != charset { flush(); pending = (charset, []) }
            pending?.bytes += bytes
            index = match.range.upperBound
        }
        flush()
        return result + text[index...]
    }

    private static func senderName(_ header: String) -> String {
        // Séparer le nom de l'adresse avant de décoder : un nom encodé peut contenir « < ».
        guard let open = header.lastIndex(of: "<") else { return shortened(decodeWords(header)) }
        let name = decodeWords(String(header[..<open])).trimmingCharacters(in: CharacterSet(charactersIn: "\" \t"))
        return shortened(name.isEmpty ? String(header[header.index(after: open)...].prefix { $0 != ">" }) : name)
    }

    /// Sans nom, le site suffit : « exemple.fr » se lit mieux que « ne-pas-repondre@exem… ».
    private static func shortened(_ name: String) -> String {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.contains(" "), let at = name.lastIndex(of: "@"), name.index(after: at) < name.endIndex else { return name }
        return String(name[name.index(after: at)...])
    }

    // MARK: - Authentification

    /// `results` : le premier « Authentication-Results », celui que Gmail ajoute au-dessus de ceux de l'expéditeur.
    static func authenticatedDomain(from header: String, results: String) -> String? {
        let address = header.lastIndex(of: "<").map { header[header.index(after: $0)...].prefix { $0 != ">" } } ?? header[...]
        guard let at = address.lastIndex(of: "@") else { return nil }
        let domain = address[address.index(after: at)...].trimmingCharacters(in: .whitespaces).lowercased()
        guard domain.contains("."), domain.utf8.allSatisfy({ isLetterOrDigit($0) || $0 == 0x2D || $0 == 0x2E }) else { return nil }
        let parts = withoutComments(results).lowercased().split(separator: ";").map { $0.split(whereSeparator: \.isWhitespace) }
        guard parts.first?.first == "mx.google.com" else { return nil }
        // Un seul verdict : le texte recopié par Gmail ne doit pas pouvoir en ajouter un.
        let verdicts = parts.filter { $0.first?.hasPrefix("dmarc=") == true }
        guard verdicts.count == 1, verdicts[0].first == "dmarc=pass",
              let checked = verdicts[0].first(where: { $0.hasPrefix("header.from=") })?.dropFirst("header.from=".count),
              checked.contains("."), domain == checked || domain.hasSuffix("." + checked) else { return nil }
        return domain
    }

    /// Sans les commentaires entre parenthèses ni les textes entre guillemets.
    private static func withoutComments(_ header: String) -> String {
        var result = "", depth = 0, isQuoted = false, isEscaped = false
        for character in header {
            if isEscaped { isEscaped = false; continue }
            switch character {
            case "\\" where isQuoted || depth > 0: isEscaped = true
            case "\"" where depth == 0: isQuoted.toggle()
            case "(" where !isQuoted: depth += 1
            case ")" where !isQuoted && depth > 0: depth -= 1
            default: if !isQuoted, depth == 0 { result.append(character) }
            }
        }
        return result
    }

    // MARK: - HTML

    /// Un seul passage du début à la fin : un mail mal formé ne doit pas bloquer l'app.
    static func strip(_ html: String) -> String {
        let source = Array(html.utf8)
        var output: [UInt8] = []
        // Un élément caché jamais refermé fait ignorer la suite : ne pas la reparcourir pour chaque balise.
        var hidden: [UInt8]?
        var index = 0
        while index < source.count {
            let byte = source[index]
            guard byte == 0x3C else {
                if hidden == nil { output.append((0x09...0x0D).contains(byte) ? 0x20 : byte) }
                index += 1
                continue
            }
            if hidden == nil, source[index...].starts(with: "<!--".utf8) {
                index += 4
                while index < source.count, !source[index...].starts(with: "-->".utf8) { index += 1 }
                index += 3
                continue
            }
            var end = index + 1
            let isClosing = end < source.count && source[end] == 0x2F
            if isClosing { end += 1 }
            let nameStart = end
            while end < source.count, isLetterOrDigit(source[end]) { end += 1 }
            let name = source[nameStart..<end].map { $0 | 0x20 }
            if let element = hidden {
                if isClosing, name == element { hidden = nil } else { index += 1; continue }
            } else if name.isEmpty, end < source.count, source[end] != 0x21, source[end] != 0x3F {
                // « 1 < 2 » : pas une balise.
                output.append(byte)
                index += 1
                continue
            } else if !isClosing, ["style", "script", "head", "title"].contains(String(decoding: name, as: UTF8.self)) {
                hidden = name
            }
            while end < source.count, source[end] != 0x3E { end += 1 }
            index = end + 1
            switch String(decoding: name, as: UTF8.self) {
            // Avec « | 0x20 », les chiffres de « h1 » ne changent pas.
            case "br", "p", "div", "tr", "table", "h1", "h2", "h3", "h4", "h5", "h6", "li", "ul", "ol", "center": output.append(0x0A)
            case "td", "th": output.append(0x20)
            default: break
            }
        }
        var text = String(decoding: output, as: UTF8.self)
            .replacing(#/&(#[xX][0-9a-fA-F]{1,6}|#\d{1,7}|[A-Za-z]{2,8});/#) { entity(String($0.1)) ?? String($0.0) }
        // Des caractères invisibles servent à remplir l'aperçu du mail.
        text.unicodeScalars.removeAll { [0x200B, 0x200C, 0x200D, 0x2060, 0xFEFF, 0xAD, 0x34F].contains($0.value) }
        return text.split(separator: "\n").map { $0.split(separator: " ").joined(separator: " ") }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private static func isLetterOrDigit(_ byte: UInt8) -> Bool {
        (0x30...0x39).contains(byte) || (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte)
    }

    private static func entity(_ name: String) -> String? {
        if name.hasPrefix("#") {
            let digits = name.dropFirst()
            let value = digits.first?.lowercased() == "x" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
            return value.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
        }
        return ["nbsp": "\u{A0}", "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "rsquo": "’", "copy": "©", "euro": "€",
                "eacute": "é", "egrave": "è", "ecirc": "ê", "agrave": "à", "acirc": "â", "ccedil": "ç", "ocirc": "ô", "ucirc": "û",
                "ugrave": "ù", "icirc": "î", "Eacute": "É", "Agrave": "À", "ndash": "–", "mdash": "—", "zwnj": "", "zwj": "", "shy": ""][name]
    }
}
