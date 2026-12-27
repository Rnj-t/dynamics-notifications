# Dynamics Notifications

App macOS native, gratuite et open source, qui montre dans l'encoche du MacBook les codes de connexion reçus par Gmail et par Messages (SMS et iMessage), dans l'esprit de la Dynamic Island.

**En cours de développement : il n'y a pas encore d'app à installer.** Les codes s'affichent autour de l'encoche ou en Liquid Glass, les réglages d'écran et de copie fonctionnent, et une fenêtre guide la connexion à Gmail et à Messages. Il manque les mises à jour, la désinstallation et l'image disque.

## Ce que fera la première version

- Repérer un code de connexion dans un message, et ignorer les montants, numéros de commande, codes promo et codes postaux.
- L'afficher autour de l'encoche, ou dans une pastille sur un écran sans encoche. Pour chaque écran, tu choisis s'il reçoit les codes, et en noir ou en Liquid Glass.
- Le copier d'un clic, ou dès son arrivée si tu l'actives, en le signalant comme confidentiel aux gestionnaires de presse-papiers.

## Tes données

Ces règles guident le développement :

- Les codes restent en mémoire : ni enregistrés sur le disque, ni écrits dans le journal.
- Les messages sont lus sur ton Mac et n'en sortent pas. L'app se connectera seulement à Gmail, pour lire tes mails, et à GitHub, pour les mises à jour.
- L'accès à Gmail et ta clé Google sont dans le trousseau de macOS. Déconnecter Gmail efface l'accès et garde la clé, que Google ne montre qu'une fois.
- Aucune statistique d'usage.

## Développer

- `Sources/Noyau` : la logique, sans interface. Testée par `swift test`, aussi sous Linux.
  - `CodeDetector` : trouve le code dans un message.
  - `MessageRecord` : lit le format enregistré par l'app Messages.
  - `Island` : ce que montre l'encoche, et pendant combien de temps.
  - `IslandLayout` : où dessiner autour de l'encoche.
  - `DisplayPreferences` : les écrans qui reçoivent les codes, et leur style.
  - `ImapReader`, `MailMessage`, `GoogleAuth`, `GoogleKey` : lisent les réponses de Gmail, les mails, la connexion Google et le fichier de la clé.
- `Sources/Connexions` : Gmail (IMAP IDLE, boîte ouverte en lecture seule) et Messages (`chat.db`, en lecture seule). Testées sur Mac avec un faux serveur et une fausse base.
- `Sources/DynamicsNotifications` : l'app. `--demo` montre des codes inventés, pour les captures (voir `Demo.swift`).
- `construire.sh` compile l'app. `essayer.sh`, sur GitHub seulement, fait arriver un faux SMS, clique sur « Copier » et fait les captures.
- `Ressources/AppIcon.icon` : l'icône en calques. macOS ajoute le verre et les variantes.
- `Sources/Prototype` : l'app de mesure, avec un menu et des notifications standard. Elle écrit les temps dans `~/Library/Logs/Dynamics Notifications/mesures.csv`, sans code, texte ni expéditeur. Ses notifications passent par macOS, qui garde le code dans son centre de notifications jusqu'à sa péremption.
- `Tests/NoyauTests` : les tests de la logique. Les messages d'exemple sont inventés.

Pourquoi ne pas utiliser les Live Activities de macOS 27.3 ? Sur un Mac sans Dynamic Island, macOS les montre dans la barre des menus, pas dans l'encoche. Et une app doit être au premier plan pour en démarrer une, alors qu'un code arrive pendant qu'on utilise une autre app.

## Licence

[MIT](LICENSE), sauf `Ressources/Gmail.png` : cette icône appartient à Google et sert seulement à indiquer qu'un code vient de Gmail. Gmail est une marque de Google LLC. Ce projet n'est ni affilié à Google, ni approuvé par Google.
