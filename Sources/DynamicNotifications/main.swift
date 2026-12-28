import AppKit
import Connexions

MainActor.assumeIsolated {
    if Arguments.contains(Updater.receiveArgument) { exit(AccountStore.receive(service: Sources.service) ? 0 : 1) }
    let delegate = AppDelegate()
    NSApplication.shared.delegate = delegate
    // `delegate` est une référence faible : `withExtendedLifetime` garde l'objet pendant toute l'exécution.
    withExtendedLifetime(delegate) { NSApplication.shared.run() }
}
