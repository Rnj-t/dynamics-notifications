import AppKit
import Noyau

/// Ce que montrent les écrans, tous ensemble : un code copié sur l'un disparaît des autres.
@MainActor
final class IslandModel: ObservableObject {
    @Published private(set) var phase = Island.Phase.idle
    @Published private(set) var confirmedID: String?
    /// Un nouveau code ou une alerte : choisir les écrans.
    var onArrival: (() -> Void)?
    var onChange: (() -> Void)?
    var onRepair: ((NoticeSource) -> Void)?
    /// Pour les captures : rien ne bouge tout seul.
    var isFrozen = false

    private let settings: Settings
    private var island = Island()
    private var timer: Timer?

    init(settings: Settings) { self.settings = settings }

    /// Faux si le code était déjà vu ou périmé.
    @discardableResult
    func receive(_ notice: CodeNotice, now: Date = Date()) -> Bool {
        guard island.receive(notice, now: now) else { return false }
        onArrival?()
        refresh()
        announce("Nouveau code de \(notice.sender)")
        if settings.copiesAutomatically {
            Clipboard.copy(notice.code)
            Task {
                // Le temps de voir le code, puis le bouton qui confirme.
                try? await Task.sleep(for: .seconds(0.65))
                confirm(notice.id)
            }
        }
        return true
    }

    func confirm(_ id: String) {
        island.confirm(id: id)
        refresh()
    }

    func copy(_ id: String) {
        guard let notice = island.copy(id: id, now: Date()) else { return }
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
        if !isFrozen || phase == .idle { island.advance(to: Date()) }
        if phase != island.phase { phase = island.phase }
        if confirmedID != island.confirmedID { confirmedID = island.confirmedID }
        if !isFrozen, let next = island.nextChange {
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

extension Island.Phase {
    var form: IslandLayout.Form {
        switch self {
        case .idle: .hidden
        case .compact, .copied: .compact
        case .expanded(let notices): .open(rows: notices.count)
        case .alert: .open(rows: 1)
        }
    }
}
