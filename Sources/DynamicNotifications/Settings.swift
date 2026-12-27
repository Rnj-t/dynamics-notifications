import AppKit
import Noyau

/// Les réglages, gardés par macOS avec ceux des autres apps.
@MainActor
final class Settings: ObservableObject {
    private enum Key { static let automatic = "copieAuto", follows = "suitLePointeur", screens = "ecrans", logos = "logos" }

    private let store: UserDefaults
    var onDisplayChange: (() -> Void)?

    /// Remplace ce que l'utilisateur avait copié : jamais sans qu'il l'ait demandé.
    @Published var copiesAutomatically: Bool { didSet { store.set(copiesAutomatically, forKey: Key.automatic) } }
    /// Chercher un logo contacte le serveur de la marque.
    @Published var showsLogos: Bool { didSet { store.set(showsLogos, forKey: Key.logos) } }
    @Published var display: DisplayPreferences {
        didSet {
            guard display != oldValue else { return }
            store.set(display.followsPointer, forKey: Key.follows)
            if let data = try? JSONEncoder().encode(display.choices) { store.set(data, forKey: Key.screens) }
            onDisplayChange?()
        }
    }

    init(store: UserDefaults = .standard) {
        self.store = store
        copiesAutomatically = store.bool(forKey: Key.automatic)
        showsLogos = store.object(forKey: Key.logos) == nil || store.bool(forKey: Key.logos)
        var choices: [String: DisplayPreferences.Choice] = [:]
        if let data = store.data(forKey: Key.screens) {
            if let read = try? JSONDecoder().decode([String: DisplayPreferences.Choice].self, from: data) {
                choices = read
            } else {
                // Illisible : mis de côté plutôt que perdu.
                store.set(data, forKey: Key.screens + "-illisible")
            }
        }
        display = DisplayPreferences(followsPointer: store.bool(forKey: Key.follows), choices: choices)
    }
}
