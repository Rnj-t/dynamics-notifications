import Foundation

/// Une réponse du serveur. Le contenu des mails arrive à part, dans `literals` : il ne peut donc pas se faire passer pour une réponse.
public struct ImapResponse: Equatable, Sendable {
    public let text: String
    public let literals: [Data]

    /// Le serveur attend la suite : il est prêt à signaler les nouveaux mails, ou demande une réponse.
    public var isContinuation: Bool { text.hasPrefix("+") }
    public var isBye: Bool { text.uppercased().hasPrefix("* BYE") }

    /// « OK », « NO » ou « BAD » si cette réponse termine la commande `tag`.
    public func status(of tag: String) -> String? {
        let words = text.split(separator: " ", maxSplits: 2)
        guard words.count >= 2, words[0] == tag else { return nil }
        return words[1].uppercased()
    }

    /// Le nombre de mails dans la boîte : le signal d'une arrivée.
    public var exists: Int? { text.wholeMatch(of: #/(?i)\* (\d+) EXISTS\s*/#).flatMap { Int($0.1) } }
    public var uidNext: UInt32? { text.firstMatch(of: #/(?i)\[UIDNEXT (\d+)\]/#).flatMap { UInt32($0.1) } }
    public var uidValidity: UInt32? { text.firstMatch(of: #/(?i)\[UIDVALIDITY (\d+)\]/#).flatMap { UInt32($0.1) } }

    /// Le numéro et l'heure d'arrivée d'un mail, sans son contenu.
    public var received: (uid: UInt32, date: Date)? {
        guard text.firstMatch(of: #/(?i)^\* \d+ FETCH /#) != nil,
              let uid = text.firstMatch(of: #/(?i)\bUID (\d+)/#).flatMap({ UInt32($0.1) }),
              let raw = text.firstMatch(of: #/(?i)\bINTERNALDATE "([^"]+)"/#),
              let date = Self.date(String(raw.1)) else { return nil }
        return (uid, date)
    }

    public var fetched: FetchedMail? {
        guard let received, let content = literals.first else { return nil }
        return FetchedMail(uid: received.uid, receivedAt: received.date, content: content)
    }

    static func date(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "d-MMM-yyyy HH:mm:ss Z"
        return formatter.date(from: text.trimmingCharacters(in: .whitespaces))
    }
}

public struct FetchedMail: Equatable, Sendable {
    public let uid: UInt32
    /// L'heure d'arrivée chez Gmail, à la seconde près.
    public let receivedAt: Date
    public let content: Data
}

public enum ImapError: Error, Equatable { case tooLong }

/// Découpe ce qui arrive du réseau en réponses complètes.
public struct ImapReader {
    private static let longestLine = 1 << 20
    private static let longestLiteral = 8 << 20
    private var buffer: [UInt8] = []

    public init() {}

    public mutating func append(_ data: Data) { buffer += data }

    /// `nil` : il manque la suite.
    public mutating func next() throws -> ImapResponse? {
        var index = 0
        var text: [UInt8] = []
        var literals: [Data] = []
        while true {
            guard let end = buffer[index...].firstIndex(of: 0x0A) else {
                if buffer.count - index > Self.longestLine { throw ImapError.tooLong }
                return nil
            }
            var line = buffer[index..<end]
            if line.last == 0x0D { line.removeLast() }
            text += line
            index = end + 1
            guard let size = Self.literalSize(line) else { break }
            guard size <= Self.longestLiteral else { throw ImapError.tooLong }
            guard buffer.count - index >= size else { return nil }
            literals.append(Data(buffer[index..<index + size]))
            index += size
        }
        buffer.removeFirst(index)
        return ImapResponse(text: String(decoding: text, as: UTF8.self), literals: literals)
    }

    /// « {1234} » en fin de ligne annonce 1234 octets de contenu.
    private static func literalSize(_ line: ArraySlice<UInt8>) -> Int? {
        guard line.last == 0x7D, let open = line.lastIndex(of: 0x7B) else { return nil }
        let digits = line[(open + 1)..<(line.endIndex - 1)]
        guard !digits.isEmpty, digits.allSatisfy({ (0x30...0x39).contains($0) }) else { return nil }
        // Un nombre trop grand pour `Int` est refusé plus haut, comme une taille excessive.
        return Int(String(decoding: digits, as: UTF8.self)) ?? .max
    }
}
