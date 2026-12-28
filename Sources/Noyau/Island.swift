import Foundation

/// Ce que montre l'encoche, et quand. L'app dessine une phase et transmet le pointeur, les clics et l'heure.
public struct Island: Equatable, Sendable {
    /// Le liseré vert autour d'un code qui vient d'être copié.
    public struct Mark: Equatable, Sendable {
        public let id: String
        /// Le liseré est arrivé au bouton, qui dit « Copié ».
        public let isConfirmed: Bool

        public init(id: String, isConfirmed: Bool) {
            self.id = id
            self.isConfirmed = isConfirmed
        }
    }

    public enum Phase: Equatable, Sendable {
        /// Rien à montrer.
        case idle
        /// Le dernier code reçu, en petit. `isCopied` : l'app l'a déjà copié seule.
        case compact([CodeNotice], isCopied: Bool)
        /// Tous les codes, le plus récent d'abord.
        case expanded([CodeNotice], mark: Mark?)
        /// Autour de l'encoche seulement : le code copié y remonte.
        case returning(CodeNotice)
        /// Autour de l'encoche seulement : il ne reste que l'icône et la coche.
        case checked(CodeNotice)
        /// Une source ne répond plus.
        case alert(NoticeSource)
    }

    /// Le déroulé d'une copie, en secondes depuis le clic. Les cotes de la maquette.
    enum CopyTime {
        static let confirmed = 0.6, returning = 1.35
        /// Une goutte copiée s'en va d'un coup, sans passer par l'encoche.
        static let gone = 1.8
        static let checked = 2.0, end = 2.7
        static let steps = [confirmed, returning, gone, checked, end]
    }

    private struct Copying: Equatable {
        let notice: CodeNotice
        /// Tous les codes affichés au moment du clic : rien ne bouge avant la fin du liseré.
        let shown: [CodeNotice]
        let start: Date
        var elapsed: TimeInterval = 0
    }

    private struct Automatic: Equatable {
        let id: String
        /// Le liseré part un peu après l'arrivée du code : le temps de le voir.
        let start: Date
        var elapsed: TimeInterval = -1
        static let delay = 0.5, trace = 0.7
    }

    private struct Alert: Equatable {
        let source: NoticeSource
        var until: Date
    }

    /// Le temps de lire un code et de cliquer.
    static let openDuration: TimeInterval = 6
    /// En sortant, refermer vite plutôt que d'un coup : le pointeur dépasse souvent sans le vouloir.
    static let leaveDuration: TimeInterval = 0.6
    /// Un code copié sans clic a sans doute servi : passé ce délai, il quitte l'écran.
    static let copiedDuration: TimeInterval = 30
    static let maximum = 3

    public private(set) var notices: [CodeNotice] = []
    private var seen: [String: Date] = [:]
    /// Les codes copiés sans clic : ils restent dans l'encoche, avec une coche.
    public private(set) var copiedAlone: Set<String> = []
    private var automatic: Automatic?
    private var copying: Copying?
    private var alert: Alert?
    private var openUntil: Date?
    private var isHovered = false
    /// Quand partent les codes copiés sans clic.
    private var leavesAt: [String: Date] = [:]

    public init() {}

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
        copying = nil
        automatic = nil
        return true
    }

    public mutating func hover(_ inside: Bool, now: Date) {
        isHovered = inside
        let soon = now.addingTimeInterval(Self.leaveDuration)
        if inside ? !notices.isEmpty : openUntil != nil { openUntil = soon }
        if !inside { alert?.until = soon }
        advance(to: now)
    }

    /// Un code copié a servi : il s'en va, une fois la copie confirmée.
    /// `staysOpen` : les autres codes restent ouverts sous le pointeur, pour en copier un second.
    public mutating func copy(id: String, staysOpen: Bool, now: Date) -> CodeNotice? {
        guard let notice = notices.first(where: { $0.id == id }) else { return nil }
        // Une copie en cours s'arrête là : le second clic compte davantage.
        copying = Copying(notice: notice, shown: notices, start: now)
        automatic = nil
        notices.removeAll { $0.id == id }
        openUntil = staysOpen && !notices.isEmpty ? now.addingTimeInterval(CopyTime.gone) : nil
        return notice
    }

    /// Copié sans clic : le code reste trente secondes dans l'encoche, pour le relire ou le recopier au besoin.
    public mutating func confirm(id: String, now: Date) {
        guard notices.contains(where: { $0.id == id }) else { return }
        copiedAlone.insert(id)
        automatic = Automatic(id: id, start: now.addingTimeInterval(Automatic.delay))
        leavesAt[id] = now.addingTimeInterval(Self.copiedDuration)
        advance(to: now)
    }

    /// Montré une fois. Un code passe avant : lui seul presse.
    public mutating func warn(_ source: NoticeSource, now: Date) {
        advance(to: now)
        alert = Alert(source: source, until: now.addingTimeInterval(Self.openDuration))
    }

    public mutating func dismissAlert() { alert = nil }

    public mutating func advance(to now: Date) {
        notices.removeAll { $0.expiresAt <= now }
        if let start = copying?.start {
            let elapsed = now.timeIntervalSince(start)
            if elapsed >= CopyTime.end { copying = nil } else { copying?.elapsed = elapsed }
        }
        if notices.isEmpty || (!isHovered && openUntil.map { $0 <= now } == true) { openUntil = nil }
        if openUntil == nil {
            automatic = nil
            // Jamais pendant que les codes sont ouverts : l'un d'eux disparaîtrait sous le pointeur.
            notices.removeAll { leavesAt[$0.id].map { $0 <= now } == true }
        }
        leavesAt = leavesAt.filter { leaving in notices.contains { $0.id == leaving.key } }
        if let start = automatic?.start { automatic?.elapsed = now.timeIntervalSince(start) }
        if let end = alert?.until, end <= now, !isHovered || !notices.isEmpty { alert = nil }
        // Recopié d'un clic, un code reste affiché jusqu'à la fin du liseré.
        copiedAlone.formIntersection((notices + (copying?.shown ?? [])).map(\.id))
        // Un message périmé ne reviendra pas : `receive` le refuserait de toute façon.
        seen = seen.filter { $0.value > now }
    }

    /// `isAttached` : autour de l'encoche. Ailleurs, chaque code est une goutte et s'en va seul.
    public func phase(isAttached: Bool) -> Phase {
        if let copying {
            if copying.elapsed < (isAttached ? CopyTime.returning : CopyTime.gone) {
                return .expanded(copying.shown, mark: Mark(id: copying.notice.id, isConfirmed: copying.elapsed >= CopyTime.confirmed))
            }
            if isAttached { return copying.elapsed < CopyTime.checked ? .returning(copying.notice) : .checked(copying.notice) }
        }
        guard let latest = notices.first else { return alert.map { .alert($0.source) } ?? .idle }
        guard openUntil != nil else { return .compact(notices, isCopied: copiedAlone.contains(latest.id)) }
        guard let automatic, automatic.elapsed >= 0 else { return .expanded(notices, mark: nil) }
        return .expanded(notices, mark: Mark(id: automatic.id, isConfirmed: automatic.elapsed >= Automatic.trace))
    }

    /// Rien à montrer, sur aucun écran.
    public var isIdle: Bool { notices.isEmpty && alert == nil && copying == nil }

    /// Quand rappeler `advance`. `nil` : rien à attendre, donc aucun minuteur à faire tourner.
    public var nextChange: Date? {
        var dates = notices.map(\.expiresAt)
        if openUntil == nil { dates += leavesAt.values }
        if let copying, let step = CopyTime.steps.first(where: { $0 > copying.elapsed }) { dates.append(copying.start.addingTimeInterval(step)) }
        if let automatic, let step = [0, Automatic.trace].first(where: { $0 > automatic.elapsed }) { dates.append(automatic.start.addingTimeInterval(step)) }
        if let openUntil, !isHovered { dates.append(openUntil) }
        if let alert, !isHovered || !notices.isEmpty { dates.append(alert.until) }
        return dates.min()
    }
}
