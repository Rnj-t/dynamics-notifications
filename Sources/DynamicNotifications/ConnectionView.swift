import AppKit
import Connexions
import Noyau
import SwiftUI

struct ConnectionView: View {
    @ObservedObject var model: ConnectionModel
    @ObservedObject var sources: Sources
    let close: () -> Void
    @State private var clientID = ""
    @State private var secret = ""
    @State private var typedWrong = false
    @State private var isTargeted = false

    /// Avant macOS 27.3, l'accès ne se limite pas à un dossier : https://support.apple.com/fr-fr/149699
    private static let limitsFolders = Demo.isOn || ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion: 27, minorVersion: 3, patchVersion: 0))
    private static let folder = "~/Library/Messages"

    var body: some View {
        VStack(alignment: .leading, spacing: 18) { content }
            .cardWindowLayout()
    }

    @ViewBuilder private var content: some View {
        switch model.step {
        case .start: start
        case .gmailIntro: gmailIntro
        case .gmailKey: gmailKey
        case .gmailManual: gmailManual
        case .gmailWrongFile(let failure): wrongFile(failure)
        case .gmailReady: gmailReady
        case .gmailWaiting: gmailWaiting
        case .gmailHelp: gmailHelp
        case .gmailRefused: gmailRefused
        case .gmailFailed(let reason): gmailFailed(reason)
        case .gmailDone: gmailDone
        case .messagesIntro: messagesIntro
        case .messagesGuide: messagesGuide
        case .messagesEmpty: messagesEmpty
        case .messagesTransfer: messagesTransfer
        case .messagesDone: messagesDone
        }
    }

    // MARK: Départ

    @ViewBuilder private var start: some View {
        Header(nil, "D’où viennent tes codes ?", "Connecte une source ou les deux. Tes messages ne quittent pas ce Mac.")
        Card {
            Row(icon: SourceIcon(source: .gmail, size: 32), "Gmail", gmailIsOn ? sources.email ?? "Connecté" : "Codes reçus par mail") {
                if gmailIsOn { Mark.ok } else { Button("Connecter…", action: model.connectGmail) }
            }
            Divider()
            Row(icon: SourceIcon(source: .messages, size: 32), "Messages", messagesIsOn ? "Connecté" : "SMS et iMessage") {
                if messagesIsOn { Mark.ok } else { Button("Connecter…", action: model.connectMessages) }
            }
        }
        Footer { Button(gmailIsOn || messagesIsOn ? "Terminé" : "Plus tard", action: close) }
    }

    private var gmailIsOn: Bool {
        switch sources.gmailState {
        case .stopped, .signInNeeded: false
        default: true
        }
    }

    private var messagesIsOn: Bool { sources.messagesState == .watching }

    // MARK: Gmail

    @ViewBuilder private var gmailIntro: some View {
        Header(.gmail, "Connecter Gmail", "Google te demande de créer une clé à ton nom. C’est à faire une seule fois.")
        Card {
            Row(icon: Mark.eye, "L’app lit, sans rien modifier", "Elle ne marque pas tes mails comme lus et n’en envoie pas.")
            Divider()
            Row(icon: Mark.lock, "L’accès reste sur ce Mac", "Il est rangé dans le trousseau de macOS.")
            Divider()
            Row(icon: Mark.warning, "Google accordera un accès complet à ta boîte", "Il n’en propose pas de plus étroit pour cette connexion rapide.")
        }
        Footer {
            Button("Plus tard") { model.go(.start) }
            Button("Continuer") { model.go(.gmailKey) }.main()
        }
    }

    @ViewBuilder private var gmailKey: some View {
        Header(.gmail, "Crée ta clé Google", "Garde cette fenêtre ouverte à côté de ton navigateur.")
        Card {
            Row(icon: Mark.number(1), "Ouvre la page de Google", "Avec le compte Gmail qui reçoit tes codes.") { Button("Ouvrir", action: model.openKeyPage).main() }
            Divider()
            Row(icon: Mark.number(2), "Choisis « Desktop app »", "Laisse le projet proposé, puis accepte les conditions.")
            Divider()
            Row(icon: Mark.number(3), "Clique sur « Download JSON »", "Google ne montre cette clé qu’une seule fois.")
        }
        Button(action: model.chooseFile) {
            Label("Glisse ici le fichier téléchargé, ou choisis-le", systemImage: "doc")
                .frame(maxWidth: .infinity, minHeight: 68)
                .background(isTargeted ? AnyShapeStyle(.tint.opacity(0.15)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(isTargeted ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])) }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, url.isFileURL else { return false }
            model.read(url)
            return true
        } isTargeted: { isTargeted = $0 }
        Footer {
            Button("Saisir à la main") { model.go(.gmailManual) }.buttonStyle(.link)
            Button("Retour") { model.go(.gmailIntro) }
        }
    }

    @ViewBuilder private var gmailManual: some View {
        Header(.gmail, "Saisis ta clé", "Copie les deux valeurs affichées par Google.")
        VStack(alignment: .leading, spacing: 6) {
            Text("Client ID")
            TextField("Client ID", text: $clientID, prompt: Text(verbatim: "….apps.googleusercontent.com"))
            Text("Client secret").padding(.top, 6)
            SecureField("Client secret", text: $secret, prompt: Text(""))
            if typedWrong {
                Text("Vérifie les deux valeurs : le Client ID finit par « .apps.googleusercontent.com », et le secret est obligatoire.")
                    .font(.subheadline).foregroundStyle(.red)
            }
        }
        .textFieldStyle(.roundedBorder).labelsHidden().controlSize(.large)
        Footer {
            Button("Retour") { model.go(.gmailKey) }
            Button("Continuer") {
                typedWrong = !model.enter(id: clientID, secret: secret)
                if !typedWrong { (clientID, secret) = ("", "") }
            }.main()
        }
    }

    @ViewBuilder private func wrongFile(_ failure: GoogleKey.Failure) -> some View {
        Header(.gmail, "Ce fichier n’est pas la bonne clé", "Rien n’a changé.")
        Card {
            if failure == .web {
                Row(icon: Mark.warning, "Clé créée pour un site web", "L’app a besoin d’une clé « Desktop app ».")
            } else {
                Row(icon: Mark.warning, "Ce n’est pas une clé Google", "Le bon fichier s’appelle « client_secret_….json ».")
            }
        }
        if failure == .web { Note("Recommence sur la page de Google et choisis « Desktop app » comme type d’application.") }
        Footer {
            Button("Rouvrir la page de Google") {
                model.openKeyPage()
                model.go(.gmailKey)
            }
            Button("Choisir un autre fichier", action: model.chooseFile).main()
        }
    }

    @ViewBuilder private var gmailReady: some View {
        Header(.gmail, "Ta clé est prête", "Il reste à donner ton accord à Google.")
        Card {
            if let file = model.file {
                Row(icon: Mark.ok, file.lastPathComponent, "Clé pour app de bureau, reconnue")
                Divider()
                Toggle(isOn: $model.trashesFile) {
                    Text("Mettre ce fichier à la corbeille")
                    Text("Il contient un secret, et l’app n’en a plus besoin.").font(.subheadline)
                }
                .toggleStyle(.checkbox).padding(.vertical, 9)
            } else {
                Row(icon: Mark.ok, "Clé Google", "Elle sera gardée dans le trousseau de ce Mac.") { Button("Changer") { model.go(.gmailKey) } }
            }
        }
        Note("Dans le navigateur, choisis **le même compte** que pour créer la clé : elle ne marche pas avec un autre.")
        Footer {
            Button("Retour") { model.go(.start) }
            Button("Se connecter avec Google", action: model.startSignIn).main()
        }
    }

    @ViewBuilder private var gmailWaiting: some View {
        Header(.gmail, "Continue dans ton navigateur", "L’app reprend toute seule dès que tu as donné ton accord.")
        Card {
            Row(icon: ProgressView().controlSize(.small), "En attente de Google…", "La demande expire au bout de cinq minutes.") { Button("Voir la page", action: model.reopenPage) }
        }
        if model.fileProblem { trashNote }
        HStack {
            Button("Google affiche une erreur ?") { model.go(.gmailHelp) }.buttonStyle(.link)
            Footer { Button("Annuler") { cancel(.gmailReady) } }
        }
    }

    private var trashNote: some View { Note("Le fichier de la clé n’a pas pu aller à la corbeille. Supprime-le toi-même : il contient un secret.") }

    @ViewBuilder private var gmailHelp: some View {
        Header(.gmail, "Google affiche une erreur ?", "Le plus souvent, ce n’est pas le bon compte.")
        Card {
            Row(icon: Mark.warning, "« client_user_mismatch »", "Choisis le compte Gmail qui a créé la clé.")
            Divider()
            Row(icon: Mark.warning, "« deleted_client »", "La clé a été supprimée chez Google. Crée-en une autre.")
        }
        Footer {
            Button("Créer une autre clé") { cancel(.gmailKey) }
            Button("Réessayer", action: model.startSignIn).main()
        }
    }

    @ViewBuilder private var gmailRefused: some View {
        Header(.gmail, "Tu n’as pas donné l’accès", "Gmail n’est pas connecté. Ta clé est conservée.")
        Card { Row(icon: Mark.warning, "L’app ne peut pas lire tes codes Gmail", "Tu peux réessayer quand tu veux.") }
        Footer {
            Button("Plus tard") { model.go(.start) }
            Button("Réessayer", action: model.startSignIn).main()
        }
    }

    @ViewBuilder private func gmailFailed(_ reason: String) -> some View {
        Header(.gmail, "La connexion à Gmail n’a pas abouti", "Gmail n’est pas connecté. Le reste de l’app continue.")
        Card { Row(icon: Mark.warning, "Réessaie, ou crée une autre clé", reason) }
        Footer {
            Button("Créer une autre clé") { model.go(.gmailKey) }
            Button("Réessayer", action: model.startSignIn).main()
        }
    }

    @ViewBuilder private var gmailDone: some View {
        Header(.gmail, "Gmail est connecté", "Le prochain code reçu s’affichera à l’écran.")
        Card {
            switch sources.gmailState {
            case .watching: Row(icon: Mark.ok, sources.email ?? "", "À l’écoute des nouveaux mails")
            case .connecting: Row(icon: ProgressView().controlSize(.small), sources.email ?? "", "Ouverture de la boîte…")
            case .retrying(let reason): Row(icon: Mark.warning, "La boîte ne répond pas encore", "L’app réessaie toute seule. Motif : \(reason).")
            case .signInNeeded(let reason): Row(icon: Mark.warning, "Google refuse l’accès", "Motif : \(reason).") { Button("Réessayer", action: model.reconnectGmail) }
            case .stopped: Row(icon: Mark.warning, "Gmail est déconnecté", "Reconnecte-le depuis cette fenêtre.") { Button("Connecter…", action: model.connectGmail) }
            }
            Divider()
            if sources.received.contains(.gmail) {
                Row(icon: Mark.ok, "Un code est arrivé", "La connexion marche du début à la fin.")
            } else {
                Row(icon: Mark.symbol("envelope"), "Faire un essai", "Gmail s’ouvre avec un mail prêt, à envoyer à toi‑même.") { Button("Préparer", action: model.sendTrialMail) }
            }
        }
        if model.fileProblem { trashNote }
        Footer {
            if !messagesIsOn { Button("Connecter Messages", action: model.connectMessages) }
            Button("Terminé", action: close).main()
        }
    }

    private func cancel(_ next: ConnectionModel.Step) {
        model.cancelSignIn()
        model.go(next)
    }

    // MARK: Messages

    @ViewBuilder private var messagesIntro: some View {
        Header(.messages, "Connecter Messages", "macOS protège tes messages. C’est à toi d’en ouvrir l’accès.")
        Card {
            if Self.limitsFolders {
                Row(icon: Mark.folder, "Un seul dossier : celui de Messages", "Pas besoin d’ouvrir tout ton disque.")
            } else {
                Row(icon: Mark.warning, "macOS ouvrira l’accès à tout ton disque", "L’app ne lit que Messages. À partir de macOS 27.3, tu peux limiter l’accès à ce dossier.")
            }
            Divider()
            Row(icon: Mark.eye, "L’app lit, sans rien modifier", "Elle ne répond pas et ne supprime rien.")
            Divider()
            Row(icon: Mark.lock, "Rien ne part sur Internet", "Tes messages sont lus sur ce Mac.")
        }
        Footer {
            Button("Plus tard", action: model.leaveMessages)
            Button("Continuer") { model.go(.messagesGuide) }.main()
        }
    }

    @ViewBuilder private var messagesGuide: some View {
        Header(.messages, "Ouvre l’accès dans Réglages Système", "Garde cette fenêtre à côté. Elle avancera toute seule.")
        Card {
            Row(icon: Mark.number(1), "Active Dynamic Notifications", "Dans « Accès complet au disque ». Absente ? Ajoute‑la avec +.") { Button("Ouvrir", action: model.openPrivacy).main() }
            if Self.limitsFolders {
                Divider()
                Row(icon: Mark.number(2), "Clique sur « Choisir un dossier »", "N’active pas l’accès à tout le disque.")
                Divider()
                Row(icon: Mark.number(3), "Choisis le dossier Messages", "⇧⌘G, puis colle \(Self.folder)") {
                    Button("Copier") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(Self.folder, forType: .string)
                    }
                }
            }
        }
        Card {
            if case .failed(.unreadable(let reason)) = sources.messagesState {
                Row(icon: Mark.warning, "Messages ne se laisse pas lire", "L’app réessaie toute seule. Motif : \(reason).")
            } else if model.stillDenied {
                Row(icon: Mark.warning, "L’app n’a pas encore accès", Self.limitsFolders ? "Vérifie le dossier choisi : \(Self.folder). C’est fait ? Relance l’app." : "C’est fait ? Relance l’app.") { Button("Relancer", action: model.relaunch) }
            } else {
                Row(icon: ProgressView().controlSize(.small), "En attente de l’accès…", nil)
            }
        }
        Footer { Button("Plus tard", action: model.leaveMessages) }
    }

    @ViewBuilder private var messagesEmpty: some View {
        Header(.messages, "Messages n’a jamais servi sur ce Mac", "Il n’y a encore aucun message à lire.")
        Card {
            Row(icon: Mark.number(1), "Ouvre Messages", "Connecte-toi avec le compte Apple de ton iPhone.") { Button("Ouvrir", action: model.openMessages).main() }
            Divider()
            Row(icon: Mark.number(2), "Reviens ici", "L’app vérifie toute seule.")
        }
        Footer { Button("Plus tard", action: model.leaveMessages) }
    }

    @ViewBuilder private var messagesTransfer: some View {
        Header(.messages, "L’accès est ouvert", "Pour recevoir aussi les SMS, ton iPhone doit les transférer.")
        Card {
            Row(icon: Mark.ok, "Dossier Messages", "L’app peut lire tes nouveaux messages")
            Divider()
            Row(icon: Mark.number(1), "Sur l’iPhone, ouvre Réglages", "Puis Apps, Messages, Transfert de SMS.")
            Divider()
            Row(icon: Mark.number(2), "Active ce Mac", "Même compte Apple sur les deux appareils.")
        }
        Note("Tu utilises Messages sur iCloud ? Le transfert est déjà actif.")
        Footer {
            Button("Plus tard") { model.go(.messagesDone) }
            Button("C’est fait") { model.go(.messagesDone) }.main()
        }
    }

    @ViewBuilder private var messagesDone: some View {
        Header(.messages, "Messages est connecté", "Le prochain code reçu s’affichera à l’écran.")
        Card {
            if messagesIsOn {
                Row(icon: Mark.ok, "iMessage et SMS transférés", "À l’écoute des nouveaux messages")
            } else {
                Row(icon: Mark.warning, "L’accès a été perdu", "Ouvre-le de nouveau dans Réglages Système.") { Button("Réparer", action: model.connectMessages) }
            }
            Divider()
            if sources.received.contains(.messages) {
                Row(icon: Mark.ok, "Un code est arrivé", "La connexion marche du début à la fin.")
            } else {
                Row(icon: Mark.symbol("message"), "Faire un essai", "Demande un code à un site, ou envoie-toi « Votre code est 482913 » depuis un autre téléphone.")
            }
        }
        Footer {
            if !gmailIsOn { Button("Connecter Gmail", action: model.connectGmail) }
            Button("Terminé", action: close).main()
        }
    }
}

// MARK: Fenêtre

@MainActor
final class ConnectionWindow: NSObject, NSWindowDelegate {
    private let model: ConnectionModel
    private var window: CardWindow?

    init(model: ConnectionModel) {
        self.model = model
        super.init()
        model.onStep = { [weak self] in self?.follow($0) }
    }

    func show() {
        if window == nil {
            let new = CardWindow(title: "Connexion", ConnectionView(model: model, sources: model.sources) { [weak self] in self?.window?.close() })
            new.delegate = self
            window = new
        }
        follow(model.step)
        window?.show()
    }

    private func follow(_ step: ConnectionModel.Step) {
        guard let window else { return }
        // À suivre pendant qu'on agit dans le navigateur ou les réglages : rester au-dessus.
        window.level = [.gmailKey, .messagesGuide].contains(step) ? .floating : .normal
        // La réponse vient d'arriver du navigateur ou des réglages : revenir devant.
        if [.gmailDone, .gmailRefused, .messagesTransfer].contains(step), window.isVisible {
            window.show()
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard [.gmailWaiting, .gmailHelp].contains(model.step) else { return }
        model.cancelSignIn()
        model.go(.start)
    }
}
