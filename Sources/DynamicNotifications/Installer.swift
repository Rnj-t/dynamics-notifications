import AppKit

/// Ouverte depuis l'image disque, l'app propose de se copier dans Applications. macOS lierait sinon ses autorisations à une copie qui disparaît.
@MainActor
enum Installer {
    private static let target = URL(filePath: "/Applications/Dynamic Notifications.app")

    /// Une image disque est en lecture seule, comme le dossier provisoire d'où macOS lance une app téléchargée et jamais déplacée.
    static var isNeeded: Bool {
        guard !Bundle.main.bundlePath.hasPrefix("/Applications/") else { return false }
        return (try? Bundle.main.bundleURL.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true
    }

    /// Au tour suivant : tant que le démarrage n'est pas fini, macOS ne met pas l'app au premier plan.
    static func start() {
        RunLoop.main.perform { MainActor.assumeIsolated { run() } }
    }

    private static func run() {
        let alert = NSAlert()
        alert.messageText = "Installer dans Applications ?"
        alert.informativeText = "L’app est ouverte sans être installée. Elle doit être dans le dossier Applications pour garder ses autorisations."
        if FileManager.default.fileExists(atPath: target.path) {
            alert.informativeText += "\n\nLa version déjà installée sera remplacée. Tes réglages sont conservés."
        }
        alert.addButton(withTitle: "Copier dans Applications")
        alert.addButton(withTitle: "Quitter").keyEquivalent = "\u{1b}"
        // Une app sans icône dans le Dock reste parfois derrière le Finder : le temps d'installer, c'est une app ordinaire.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        // Même si macOS laisse le Finder devant, l'alerte reste visible au-dessus de sa fenêtre.
        alert.window.level = .floating
        guard alert.runModal() == .alertFirstButtonReturn else { return NSApp.terminate(nil) }
        do {
            try install()
            try Relaunch.afterQuitting(target.path)
        } catch {
            let failure = NSAlert()
            failure.alertStyle = .warning
            failure.messageText = "L’app n’a pas été installée"
            failure.informativeText = "\(error.localizedDescription)\n\nTes réglages sont intacts. Glisse toi-même l’app dans le dossier Applications."
            failure.runModal()
            NSApp.terminate(nil)
        }
    }

    private struct Refusal: LocalizedError {
        let errorDescription: String?
    }

    private static func install() throws {
        let files = FileManager.default
        // Copier d'abord à côté : si le disque est plein, la version en place n'est pas touchée.
        let waiting = target.deletingLastPathComponent().appending(path: ".Dynamic Notifications-nouvelle")
        try? files.removeItem(at: waiting)
        defer { try? files.removeItem(at: waiting) }
        try files.copyItem(at: Bundle.main.bundleURL, to: waiting)
        clearQuarantine(waiting)
        guard files.fileExists(atPath: target.path) else { return try files.moveItem(at: waiting, to: target) }
        guard Bundle(url: target)?.bundleIdentifier == Bundle.main.bundleIdentifier else {
            throw Refusal(errorDescription: "Une autre app porte déjà ce nom dans Applications.")
        }
        try quitOthers()
        _ = try files.replaceItemAt(target, withItemAt: waiting)
    }

    /// macOS a déjà demandé l'accord pour ouvrir cette app. Avec cette marque, il lancerait aussi la copie depuis un dossier provisoire.
    private static func clearQuarantine(_ app: URL) {
        let inside = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        for file in [app] + inside { removexattr(file.path, "com.apple.quarantine", XATTR_NOFOLLOW) }
    }

    private static func quitOthers() throws {
        OtherCopies.running.forEach { $0.terminate() }
        let limit = Date() + 5
        while !OtherCopies.running.isEmpty, Date() < limit { RunLoop.current.run(until: Date() + 0.1) }
        guard OtherCopies.running.isEmpty else { throw Refusal(errorDescription: "La version déjà ouverte ne s’est pas fermée. Quitte-la, puis réessaie.") }
    }
}

@MainActor
enum OtherCopies {
    /// macOS garde un instant dans sa liste une app qui vient de se fermer : vérifier que son processus existe encore.
    static var running: [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .filter { $0 != .current && !$0.isTerminated && kill($0.processIdentifier, 0) == 0 }
    }
}

@MainActor
enum Relaunch {
    /// Une deuxième copie se fermerait aussitôt : attendre que celle-ci soit partie. Juste après, macOS refuse parfois d'ouvrir : réessayer.
    static func afterQuitting(_ path: String) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; for i in 1 2 3 4 5; do /usr/bin/open \"$2\" && exit; sleep 0.5; done", "sh", "\(getpid())", path]
        try process.run()
        NSApp.terminate(nil)
    }
}
