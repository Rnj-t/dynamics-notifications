# Dynamic Notifications

App macOS native, gratuite et open source, qui montre dans l'encoche du MacBook les codes de connexion reçus par Gmail et par Messages (SMS et iMessage), dans l'esprit de la Dynamic Island.

## Installer

Il faut un Mac à puce Apple et macOS 26 ou plus récent.

1. Télécharge `Dynamic-Notifications.dmg` dans la [dernière version](https://github.com/Rnj-t/dynamics-notifications/releases/latest), ouvre-le, puis glisse l'app dans Applications.
2. Au premier lancement, macOS prévient qu'il ne peut pas vérifier l'app : elle n'est pas validée par Apple, ce qui demande un abonnement payant. Pour l'ouvrir quand même : Réglages Système, Confidentialité et sécurité, « Ouvrir quand même ».
3. L'app te guide ensuite pour connecter Gmail et Messages.

Ouverte sans avoir été glissée, l'app propose de se copier elle-même dans Applications.

## Mettre à jour

L'app cherche une nouvelle version sur GitHub toutes les six heures, et l'installe seule quand aucun code n'est affiché et qu'aucune de ses fenêtres n'est ouverte. Tu peux désactiver ce réglage, ou choisir « Rechercher une mise à jour… » dans le menu.

Avant d'être installée, la nouvelle version doit être complète, signée par le même certificat et plus récente. Si elle ne démarre pas, la précédente revient. macOS lie chaque secret du trousseau à la version de l'app qui l'a rangé : la version en place transmet donc l'accès à Gmail à la nouvelle, sans l'écrire dans un fichier.

La toute première version, 1.0 (10), ne sait pas encore se mettre à jour : télécharge la suivante et glisse-la dans Applications. Si Gmail était déjà connecté, macOS demande alors une fois le mot de passe de ta session.

## Désinstaller

Dans les réglages de l'app : « Désinstaller… ». L'app va dans la corbeille. L'accès à Gmail, ta clé Google, l'accès à Messages et les fichiers temporaires sont effacés. Tu choisis de garder ou non tes réglages.

Mettre l'app à la corbeille à la main laisse l'accès à Gmail dans le trousseau de macOS.

## Ce que fait l'app

- Repérer un code de connexion dans un message, et ignorer les montants, numéros de commande, codes promo et codes postaux.
- L'afficher autour de l'encoche, ou dans une goutte sous la barre des menus sur un écran sans encoche. Pour chaque écran, tu choisis s'il reçoit les codes. Sans encoche, tu choisis aussi entre le noir et le Liquid Glass.
- Montrer le temps qui reste, puis se réduire à l'expéditeur, au code et au minuteur. Au survol, tous les codes reviennent.
- Montrer le logo de l'expéditeur d'un mail, sinon l'icône de son site, sinon son initiale. La première fois, le code n'attend pas le logo : il arrive ensuite, et reste pour les fois suivantes.
- Le copier d'un clic, ou dès son arrivée si tu l'actives, en le signalant comme confidentiel aux gestionnaires de presse-papiers.
- Retirer de l'écran un code copié dès son arrivée, au bout de 30 secondes. Le presse-papiers le garde.

## Tes données

Ces règles guident le développement :

- Les codes restent en mémoire : ni enregistrés sur le disque, ni écrits dans le journal.
- Les messages sont lus sur ton Mac et n'en sortent pas. L'app se connecte à Google, pour lire tes mails, à GitHub, pour les mises à jour, et aux serveurs des marques, pour leurs logos.
- Pour montrer le logo de l'expéditeur d'un mail, elle demande au DNS où sa marque le publie (norme BIMI), puis le télécharge. Si la marque n'en publie pas, elle prend l'icône de son site. Le serveur contacté voit ton adresse IP. Elle ne le fait qu'à l'arrivée d'un code, et si Gmail a authentifié l'expéditeur.
- Les logos sont gardés dans `~/Library/Caches/app.dynamicnotifications/logos`, un fichier par domaine : ce dossier montre donc quelles marques t'ont envoyé un code. Un logo est renouvelé après 90 jours, une recherche sans résultat est refaite après 30 jours, au code suivant. Désactiver les logos dans les réglages, ou désinstaller l'app, efface ce dossier.
- L'accès à Gmail et ta clé Google sont dans le trousseau de macOS. Déconnecter Gmail efface l'accès et garde la clé, que Google ne montre qu'une fois.
- Le journal, `~/Library/Logs/Dynamic Notifications.log`, parle seulement des mises à jour et de la désinstallation.
- Aucune statistique d'usage.

## Développer

- `Sources/Noyau` : la logique, sans interface. Testée par `swift test`, aussi sous Linux.
  - `CodeDetector` : trouve le code dans un message.
  - `MessageRecord` : lit le format enregistré par l'app Messages.
  - `Island` : ce que montre l'encoche, et pendant combien de temps.
  - `IslandLayout` : où dessiner autour de l'encoche.
  - `DisplayPreferences` : les écrans qui reçoivent les codes, et leur style.
  - `Bimi` : lit où une marque publie son logo.
  - `SiteIcon`, `LogoShelf` : l'icône d'un site et sa place dans le rond, puis les logos gardés sur le disque.
  - `Release`, `UpdateState` : la version publiée, et les étapes d'une mise à jour.
  - `ImapReader`, `MailMessage`, `GoogleAuth`, `GoogleKey` : lisent les réponses de Gmail, les mails, la connexion Google et le fichier de la clé.
- `Sources/Connexions` : Gmail (IMAP IDLE, boîte ouverte en lecture seule) et Messages (`chat.db`, en lecture seule). Testées sur Mac avec un faux serveur et une fausse base.
  `LogoFinder` cherche les logos.
- `Sources/DynamicNotifications` : l'app. `--demo` montre des codes inventés, pour les captures (voir `Demo.swift`).
- `construire.sh` compile l'app. `essayer.sh`, sur GitHub seulement, fait arriver un faux SMS, clique sur « Copier » et fait les captures.
- `Outils/image-disque.sh` prépare le .dmg, et `Outils/essayer-image-disque.sh` l'essaie comme un utilisateur. Sur GitHub seulement.
- `Ressources/remplacer.sh` et `Ressources/desinstaller.sh` : lancés par l'app quand elle se ferme pour se mettre à jour ou se désinstaller. `Outils/essayer-mise-a-jour.sh` et `Outils/essayer-desinstallation.sh` les essaient sur GitHub.
- `Ressources/AppIcon.icon` : l'icône en calques. macOS ajoute le verre et les variantes.
- `Sources/Prototype` : l'app de mesure, avec un menu et des notifications standard. Elle écrit les temps dans `~/Library/Logs/Dynamic Notifications/mesures.csv`, sans code, texte ni expéditeur. Ses notifications passent par macOS, qui garde le code dans son centre de notifications jusqu'à sa péremption.
- `Tests/NoyauTests` : les tests de la logique. Les messages d'exemple sont inventés.

Pourquoi ne pas utiliser les Live Activities de macOS 27.3 ? Sur un Mac sans Dynamic Island, macOS les montre dans la barre des menus, pas dans l'encoche. Et une app doit être au premier plan pour en démarrer une, alors qu'un code arrive pendant qu'on utilise une autre app.

**Fusionner.** `main` n'accepte qu'une pull request à jour, dont l'essai « pret » a réussi : il résume tous les autres. Il se lance sur les branches `claude/…`.

**Signature.** Toutes les versions sont signées par le même certificat, gardé dans le secret `CERTIFICAT` de l'environnement GitHub « publication », réservé à `main`. Sans lui, macOS redemanderait les autorisations à chaque version, et rien n'est publié. Pour publier sa propre version : lancer une fois `Outils/creer-certificat.sh`, puis coller le résultat dans ce secret.

## Licence

[MIT](LICENSE), sauf `Ressources/Gmail.png` : cette icône appartient à Google et sert seulement à indiquer qu'un code vient de Gmail. Gmail est une marque de Google LLC. Ce projet n'est ni affilié à Google, ni approuvé par Google.
