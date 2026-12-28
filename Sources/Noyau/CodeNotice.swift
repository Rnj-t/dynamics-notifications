import Foundation

public enum NoticeSource: String, Sendable { case gmail, messages }

/// Un code reçu, prêt à être montré dans l'encoche. Il reste en mémoire : ni enregistré, ni écrit dans le journal.
public struct CodeNotice: Equatable, Identifiable, Sendable {
    /// L'identifiant du message d'origine : relire le même message ne crée pas de doublon.
    public let id: String
    public let code: DetectedCode
    /// Qui l'envoie, par exemple « Doctolib » ou « +33 6 00 00 00 00 ».
    public let sender: String
    /// Son domaine, seulement si Gmail a vérifié qu'il vient bien de lui. Sert à trouver son logo.
    public let senderDomain: String?
    public let source: NoticeSource
    public let receivedAt: Date

    public init(id: String, code: DetectedCode, sender: String, senderDomain: String? = nil, source: NoticeSource, receivedAt: Date) {
        self.id = id
        self.code = code
        self.sender = sender
        self.senderDomain = senderDomain
        self.source = source
        self.receivedAt = receivedAt
    }

    /// La première lettre ou le premier chiffre de l'expéditeur.
    public var senderInitial: String { sender.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? "?" }

    /// Toujours la même couleur pour un même expéditeur, même après une relance.
    public func senderColor(among count: Int) -> Int { sender.unicodeScalars.reduce(0) { ($0 * 31 + Int($1.value)) % 9973 } % count }

    /// Vrai si le message annonce sa durée. Sinon, l'app n'en montre pas : elle serait inventée.
    public var hasKnownExpiry: Bool { code.validMinutes != nil }

    /// La durée annoncée par le message, sinon dix minutes.
    public var expiresAt: Date { receivedAt.addingTimeInterval(Double(code.validMinutes ?? 10) * 60) }

    /// La part du temps annoncé qui reste, entre 0 et 1.
    public func remainingShare(at date: Date) -> Double {
        let total = expiresAt.timeIntervalSince(receivedAt)
        return total > 0 ? min(1, max(0, expiresAt.timeIntervalSince(date) / total)) : 0
    }

    /// « 10 min », arrondi au-dessus.
    public func minutesLeft(at date: Date) -> Int { max(1, Int((expiresAt.timeIntervalSince(date) / 60).rounded(.up))) }

    /// « 09:41 »
    public func countdown(at date: Date) -> String {
        let seconds = max(0, Int(expiresAt.timeIntervalSince(date).rounded(.up)))
        func two(_ number: Int) -> String { number < 10 ? "0\(number)" : "\(number)" }
        return "\(two(seconds / 60)):\(two(seconds % 60))"
    }

    /// Les derniers 20 % du temps annoncé : une part, pas des minutes, pour convenir aux codes courts comme aux longs.
    public func isAlmostOver(at date: Date) -> Bool { remainingShare(at: date) <= 0.2 }

    /// Le temps entre deux battements de l'anneau : de plus en plus court, à la moitié puis à la fin du temps annoncé.
    public func pulsePeriod(at date: Date) -> TimeInterval {
        if isAlmostOver(at: date) { return 1 }
        return remainingShare(at: date) <= 0.5 ? 1.8 : 3
    }
}

// « print » et l'interpolation passent par ici : un code ne doit pas se retrouver dans le journal par accident.
extension DetectedCode: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "code masqué (\(value.count) caractères)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }
}
