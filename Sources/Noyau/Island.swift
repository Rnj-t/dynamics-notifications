import Foundation

/// Ce que montre l'encoche, et quand. L'app dessine `phase` et transmet le pointeur, les clics et l'heure.
public struct Island: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        /// L'encoche seule : rien à montrer.
        case idle
        /// Une source et un code, de part et d'autre de l'encoche.
        case compact(CodeNotice)
        /// Le panneau ouvert, le code le plus récent d'abord.
        case expanded([CodeNotice])
        case copied(CodeNotice)
        /// Une source ne répond plus.
        case alert(NoticeSource)
    }

    /// Le temps de lire un code et de cliquer.
    static let openDuration: TimeInterval = 6
    static let copiedDuration: TimeInterval = 1.6
    static let maximum = 3

    public private(set) var notices: [CodeNotice] = []
    private var seen: [String: Date] = [:]
    /// Le code que l'app vient de copier seule : son bouton le dit tant que le panneau est ouvert.
    public private(set) var confirmedID: String?
    private var alert: (source: NoticeSource, until: Date)?
    private var openUntil: Date?
    private var copied: (notice: CodeNotice, until: Date)?
    private var isHovered = false

    public init() {}

    public static func == (a: Island, b: Island) -> Bool {
        a.notices == b.notices && a.seen == b.seen && a.openUntil == b.openUntil && a.isHovered == b.isHovered
            && a.confirmedID == b.confirmedID && a.alert?.source == b.alert?.source && a.alert?.until == b.alert?.until
            && a.copied?.notice == b.copied?.notice && a.copied?.until == b.copied?.until
    }

    /// Faux si le code n'est pas montré : déjà vu, ou périmé, par exemple au réveil du Mac.
    @discardableResult
    public mutating func receive(_ notice: CodeNotice, now: Date) -> Bool {
        advance(to: now)
        guard seen[notice.id] == nil, notice.expiresAt > now else { return false }
        seen[notice.id] = notice.expiresAt
        // Le même code du même expéditeur, renvoyé ou reçu deux fois : garder un seul exemplaire, le plus récent.
        notices.removeAll { $0.code.value == notice.code.value && $0.sender == notice.sender }
        notices.append(notice)
        notices.sort { $0.receivedAt > $1.receivedAt }
        notices = Array(notices.prefix(Self.maximum))
        openUntil = now.addingTimeInterval(Self.openDuration)
        copied = nil
        confirmedID = nil
        return true
    }

    public mutating func hover(_ inside: Bool, now: Date) {
        isHovered = inside
        // En sortant, refermer vite plutôt que d'un coup : le pointeur dépasse souvent sans le vouloir.
        if !inside, openUntil != nil { openUntil = now.addingTimeInterval(0.6) }
        if inside, !notices.isEmpty { openUntil = now.addingTimeInterval(0.6) }
        if !inside, let source = alert?.source { alert = (source, now.addingTimeInterval(0.6)) }
        advance(to: now)
    }

    /// Un code copié a servi : il quitte l'encoche.
    public mutating func copy(id: String, now: Date) -> CodeNotice? {
        guard let notice = notices.first(where: { $0.id == id }) else { return nil }
        notices.removeAll { $0.id == id }
        copied = (notice, now.addingTimeInterval(Self.copiedDuration))
        openUntil = nil
        return notice
    }

    /// Copié sans clic : le code reste dans l'encoche, pour le recopier au besoin.
    public mutating func confirm(id: String) {
        if notices.contains(where: { $0.id == id }) { confirmedID = id }
    }

    /// Montré une fois. Un code passe avant : lui seul presse.
    public mutating func warn(_ source: NoticeSource, now: Date) {
        advance(to: now)
        alert = (source, now.addingTimeInterval(Self.openDuration))
    }

    public mutating func dismissAlert() { alert = nil }

    public mutating func dismiss(id: String) {
        notices.removeAll { $0.id == id }
        if notices.isEmpty { openUntil = nil }
    }

    public mutating func advance(to now: Date) {
        notices.removeAll { $0.expiresAt <= now }
        if let end = copied?.until, end <= now { copied = nil }
        if notices.isEmpty || (!isHovered && openUntil.map { $0 <= now } == true) { openUntil = nil }
        if openUntil == nil { confirmedID = nil }
        if let end = alert?.until, end <= now, !isHovered || !notices.isEmpty { alert = nil }
        // Un message périmé ne reviendra pas : `receive` le refuserait de toute façon.
        seen = seen.filter { $0.value > now }
    }

    public var phase: Phase {
        if let copied { return .copied(copied.notice) }
        guard let latest = notices.first else { return alert.map { .alert($0.source) } ?? .idle }
        return openUntil != nil ? .expanded(notices) : .compact(latest)
    }

    /// Quand rappeler `advance`. `nil` : rien à attendre, donc aucun minuteur à faire tourner.
    public var nextChange: Date? {
        var dates = notices.map(\.expiresAt)
        if let copied { dates.append(copied.until) }
        if let openUntil, !isHovered { dates.append(openUntil) }
        if let alert, !isHovered || !notices.isEmpty { dates.append(alert.until) }
        return dates.min()
    }
}
