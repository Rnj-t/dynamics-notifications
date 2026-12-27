import Foundation

public enum NoticeSource: String, Sendable { case gmail, messages }

/// Un code reçu, prêt à être montré dans l'encoche. Il reste en mémoire : ni enregistré, ni écrit dans le journal.
public struct CodeNotice: Equatable, Identifiable, Sendable {
    /// L'identifiant du message d'origine : relire le même message ne crée pas de doublon.
    public let id: String
    public let code: DetectedCode
    /// Qui l'envoie, par exemple « Doctolib » ou « +33 6 00 00 00 00 ».
    public let sender: String
    public let source: NoticeSource
    public let receivedAt: Date

    public init(id: String, code: DetectedCode, sender: String, source: NoticeSource, receivedAt: Date) {
        self.id = id
        self.code = code
        self.sender = sender
        self.source = source
        self.receivedAt = receivedAt
    }

    /// La durée annoncée par le message, sinon dix minutes.
    public var expiresAt: Date { receivedAt.addingTimeInterval(Double(code.validMinutes ?? 10) * 60) }
}

// « print » et l'interpolation passent par ici : un code ne doit pas se retrouver dans le journal par accident.
extension DetectedCode: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "code masqué (\(value.count) caractères)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }
}
