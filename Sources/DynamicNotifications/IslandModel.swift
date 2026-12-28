import AppKit
import Noyau

/// Ce que montrent les écrans, tous ensemble : un code copié sur l'un disparaît des autres.
@MainActor
final class IslandModel: ObservableObject {
    @Published private(set) var island = Island()
    /// Un nouveau code ou une alerte : choisir les écrans.
    var onArrival: (() -> Void)?
    var onChange: (() -> Void)?
    var onRepair: ((NoticeSource) -> Void)?
    /// Pour les captures : rien ne bouge tout seul.
    var isFrozen = false

    let settings: Settings
    let logos = LogoStore()
    private var timer: Timer?

    init(settings: Settings) {
        self.settings = settings
        settings.onLogosOff = { [logos] in logos.forget() }
    }

    /// Faux si le code était déjà vu ou périmé.
    @discardableResult
    func receive(_ notice: CodeNotice, now: Date = Date()) -> Bool {
        guard island.receive(notice, now: now) else { return false }
        // Le code s'affiche sans attendre le logo.
        if settings.showsLogos, let domain = notice.senderDomain { logos.load(domain) }
        onArrival?()
        refresh()
        announce("Nouveau code de \(notice.sender)")
        if settings.copiesAutomatically {
            Clipboard.copy(notice.code)
            island.confirm(id: notice.id, now: now)
            refresh()
        }
        return true
    }

    /// Pour les captures : un moment précis, figé.
    func freeze(_ island: Island) {
        isFrozen = true
        self.island = island
        onArrival?()
        onChange?()
    }

    func copy(_ id: String, staysOpen: Bool) {
        guard let notice = island.copy(id: id, staysOpen: staysOpen, now: Date()) else { return }
        Clipboard.copy(notice.code)
        announce("Code copié")
        refresh()
    }

    func warn(_ source: NoticeSource) {
        island.warn(source, now: Date())
        onArrival?()
        refresh()
    }

    func repair(_ source: NoticeSource) {
        island.dismissAlert()
        refresh()
        onRepair?(source)
    }

    func hover(_ inside: Bool) {
        guard !isFrozen else { return }
        island.hover(inside, now: Date())
        refresh()
    }

    func refresh() {
        timer?.invalidate()
        timer = nil
        guard !isFrozen else { return }
        island.advance(to: Date())
        if let next = island.nextChange {
            // Un peu après l'heure prévue : juste avant, `advance` ne changerait rien.
            timer = Timer.scheduledTimer(withTimeInterval: max(0, next.timeIntervalSinceNow) + 0.02, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        onChange?()
    }

    /// Le panneau ne prend pas le clavier : VoiceOver ne le verrait pas arriver.
    private func announce(_ text: String) {
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}
