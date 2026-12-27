// Appuie sur Entrée : le bouton principal d'une alerte.
import CoreGraphics
import Foundation

for down in [true, false] {
    CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: down)?.post(tap: .cghidEventTap)
    usleep(50_000)
}
