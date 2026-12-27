# Dynamics Notifications

App macOS native, gratuite et open source, qui montre dans l'encoche du MacBook les codes de connexion reçus par Gmail et par Messages (SMS et iMessage), dans l'esprit de la Dynamic Island.

**En cours de développement : il n'y a pas encore d'app à installer.** La logique existe et elle est testée. L'interface et la connexion à Gmail et à Messages restent à faire.

## Ce que fera la première version

- Repérer un code de connexion dans un message, et ignorer les montants, numéros de commande, codes promo et codes postaux.
- L'afficher autour de l'encoche, ou dans une pastille sur un écran sans encoche.
- Le copier d'un clic, en le signalant comme confidentiel aux gestionnaires de presse-papiers.

## Tes données

Ces règles guident le développement :

- Les codes restent en mémoire : ni enregistrés sur le disque, ni écrits dans le journal.
- Les messages sont lus sur ton Mac et n'en sortent pas. L'app se connectera seulement à Gmail, pour lire tes mails, et à GitHub, pour les mises à jour.
- Aucune statistique d'usage.

## Développer

- `Sources/Noyau` : la logique, sans interface. Testée par `swift test`, aussi sous Linux.
  - `CodeDetector` : trouve le code dans un message.
  - `MessageRecord` : lit le format enregistré par l'app Messages.
  - `Island` : ce que montre l'encoche, et pendant combien de temps.
  - `IslandLayout` : où dessiner autour de l'encoche.
- `Tests/NoyauTests` : les tests de la logique. Les messages d'exemple sont inventés.

Pourquoi ne pas utiliser les Live Activities de macOS 27.3 ? Sur un Mac sans Dynamic Island, macOS les montre dans la barre des menus, pas dans l'encoche. Et une app doit être au premier plan pour en démarrer une, alors qu'un code arrive pendant qu'on utilise une autre app.

## Licence

[MIT](LICENSE)
