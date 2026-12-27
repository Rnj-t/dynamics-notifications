import AppKit
import Noyau
import UserNotifications

/// Montre un code dans une notification macOS. Un clic, ou « Copier », le met dans le presse-papiers.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private var notices: [String: CodeNotice] = [:]
    private(set) var isRefused = false

    func start() {
        center.delegate = self
        let copy = UNNotificationAction(identifier: "copier", title: "Copier")
        center.setNotificationCategories([UNNotificationCategory(identifier: "code", actions: [copy], intentIdentifiers: [])])
        // Des codes d'un lancement précédent ont pu rester dans le centre de notifications.
        clear()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            Task { @MainActor in self.isRefused = !granted }
        }
    }

    func show(_ notice: CodeNotice) async {
        notices[notice.id] = notice
        let content = UNMutableNotificationContent()
        content.title = "\(notice.code.display) · \(notice.sender)"
        content.body = "Clique pour copier le code."
        content.categoryIdentifier = "code"
        content.sound = .default
        try? await center.add(UNNotificationRequest(identifier: notice.id, content: content, trigger: nil))
        // Un code périmé ne doit pas rester dans le centre de notifications.
        Task {
            try? await Task.sleep(for: .seconds(max(0, notice.expiresAt.timeIntervalSinceNow)))
            remove(notice.id)
        }
    }

    func clear() {
        center.removeAllDeliveredNotifications()
        notices = [:]
    }

    private func remove(_ id: String) {
        center.removeDeliveredNotifications(withIdentifiers: [id])
        notices[id] = nil
    }

    private func copy(_ id: String) {
        guard let notice = notices[id] else { return }
        let board = NSPasteboard.general
        // Marqué confidentiel : les gestionnaires de presse-papiers ne l'enregistrent pas.
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        board.declareTypes([.string, concealed], owner: nil)
        board.setString("", forType: concealed)
        board.setString(notice.code.value, forType: .string)
        remove(id)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier != UNNotificationDismissActionIdentifier else { return }
        let id = response.notification.request.identifier
        await copy(id)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
