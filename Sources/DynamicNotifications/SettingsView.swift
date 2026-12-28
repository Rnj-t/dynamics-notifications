import AppKit
import Noyau
import SwiftUI

/// Ce que les réglages demandent au reste de l'app.
struct SettingsActions {
    let tryCode: () -> Void
    let update: () -> Void
    let uninstall: () -> Void
}

struct SettingsView: View {
    @ObservedObject var settings: Settings
    let actions: SettingsActions
    @State private var screens = Screen.all

    var body: some View {
        Form {
            Section {
                Picker("Recevoir les codes sur", selection: $settings.display.followsPointer) {
                    Text("Les écrans choisis").tag(false)
                    Text("L’écran que j’utilise").tag(true)
                }
            }
            Section {
                ForEach(screens, id: \.info.id) { row($0) }
            } header: {
                Text("Écrans")
            } footer: {
                Text(footer).font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section("Copie") {
                Toggle(isOn: $settings.copiesAutomatically) {
                    Text("Copier le code dès son arrivée")
                    Text("Remplace ce que tu avais copié.")
                }
            }
            Section("Expéditeur") {
                Toggle(isOn: $settings.showsLogos) {
                    Text("Afficher le logo des expéditeurs de mails")
                    Text("Le serveur de la marque voit ton adresse IP. Les logos sont gardés sur ce Mac. Désactiver les efface.")
                }
            }
            Section {
                LabeledContent("Vérifier l’affichage") { Button("Recevoir un code d’essai", action: actions.tryCode) }
            }
            Section("Mises à jour") {
                Toggle(isOn: $settings.updatesAutomatically) {
                    Text("Installer les mises à jour automatiquement")
                    Text("Jamais pendant qu’un code est affiché.")
                }
                LabeledContent("Version \(Updater.label)") { Button("Rechercher une mise à jour…", action: actions.update) }
            }
            Section {
                LabeledContent("Retirer l’app de ce Mac") { Button("Désinstaller…", action: actions.uninstall) }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 520)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in screens = Screen.all }
    }

    private func row(_ screen: Screen) -> some View {
        HStack(spacing: 12) {
            Image(systemName: screen.info.hasNotch ? "macbook" : "display").font(.system(size: 20)).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(screen.name)
                Text(screen.info.hasNotch ? "Avec encoche" : "Sans encoche").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            // Autour de l'encoche, c'est toujours en noir : rien à choisir.
            if !screen.info.hasNotch {
                Picker("Style, \(screen.name)", selection: binding(screen, get: { settings.display.style(screen.info) }, set: { $0.style = $1 })) {
                    Text("Noir").tag(IslandStyle.dark)
                    Text("Liquid Glass").tag(IslandStyle.glass)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            Toggle("Recevoir sur \(screen.name)", isOn: binding(screen, get: { settings.display.followsPointer || settings.display.isOn(screen.info) }, set: { $0.isOn = $1 }))
                .toggleStyle(.switch).labelsHidden().disabled(settings.display.followsPointer)
        }
    }

    private func binding<Value>(_ screen: Screen, get: @escaping () -> Value, set: @escaping (inout DisplayPreferences.Choice, Value) -> Void) -> Binding<Value> {
        Binding(get: get) { value in
            var choice = settings.display.choices[screen.info.id] ?? .init()
            set(&choice, value)
            settings.display.choices[screen.info.id] = choice
        }
    }

    private var footer: String {
        if settings.display.followsPointer { return "Le code arrive sur l’écran où se trouve le pointeur." }
        return screens.contains { settings.display.isOn($0.info) }
            ? "Si aucun écran choisi n’est branché, le code arrive sur l’écran principal."
            : "Aucun écran choisi : le code arrive sur l’écran principal."
    }
}

@MainActor
final class SettingsWindow {
    private var window: NSWindow?
    private let settings: Settings
    private let actions: SettingsActions

    init(settings: Settings, actions: SettingsActions) {
        self.settings = settings
        self.actions = actions
    }

    func show() {
        if window == nil {
            let new = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(settings: settings, actions: actions)))
            new.styleMask = [.titled, .closable]
            new.title = "Réglages"
            new.isReleasedWhenClosed = false
            // La fenêtre n'a pas encore sa taille : centrée maintenant, elle s'ouvrirait de travers.
            new.layoutIfNeeded()
            if let size = new.contentView?.fittingSize { new.setContentSize(size) }
            new.center()
            window = new
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
