// Glisse d'un point de l'écran à un autre, comptés depuis le coin haut gauche : swift Outils/glisser.swift x1 y1 x2 y2
import CoreGraphics
import Foundation

let n = CommandLine.arguments.dropFirst().compactMap(Double.init)
guard n.count == 4 else { fatalError("Usage : glisser.swift x1 y1 x2 y2") }
func mouse(_ type: CGEventType, _ t: Double) {
    let point = CGPoint(x: n[0] + (n[2] - n[0]) * t, y: n[1] + (n[3] - n[1]) * t)
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
    usleep(40_000)
}
mouse(.mouseMoved, 0)
mouse(.leftMouseDown, 0)
usleep(300_000)
for i in 1...25 { mouse(.leftMouseDragged, Double(i) / 25) }
usleep(500_000)
mouse(.leftMouseUp, 1)
