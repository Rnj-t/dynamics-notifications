// Clique sur le bouton principal de l'alerte ouverte par l'app : swift Outils/accepter.swift
import CoreGraphics
import Foundation

let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
let alert = windows.lazy
    .filter { ($0[kCGWindowOwnerName as String] as? String)?.replacingOccurrences(of: " ", with: "") == "DynamicsNotifications" }
    .compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
    // L'icône de la barre des menus est aussi une fenêtre.
    .first { $0.height > 150 }
guard let alert else {
    print("Aucune alerte")
    exit(1)
}
print("Alerte : \(alert)")
// Les fenêtres sont listées de la plus haute à la plus basse : celle du Finder ne doit pas cacher l'alerte.
let above = windows.prefix { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } != alert }
if above.contains(where: { $0[kCGWindowOwnerName as String] as? String == "Finder" && $0[kCGWindowLayer as String] as? Int == 0 }) {
    print("Le Finder cache l'alerte")
    exit(1)
}
func click(_ point: CGPoint) {
    for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
        usleep(80_000)
    }
}
// Dans une app en arrière-plan, le premier clic peut ne servir qu'à la mettre devant : un clic dans le vide, puis le bouton, au-dessus de « Quitter ».
click(CGPoint(x: alert.midX, y: alert.minY + 20))
usleep(500_000)
click(CGPoint(x: alert.midX, y: alert.maxY - 64))
