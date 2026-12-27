#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Où dessiner autour de l'encoche. Coordonnées de macOS : l'origine est en bas à gauche de l'écran.
public struct IslandLayout: Equatable, Sendable {
    public let screen: CGRect
    /// `nil` sur un écran sans encoche.
    public let notch: CGRect?
    private let barHeight: CGFloat

    /// `left` et `right` : les zones libres de part et d'autre de l'encoche (`NSScreen.auxiliaryTopLeftArea` et `auxiliaryTopRightArea`).
    public init(screen: CGRect, left: CGRect?, right: CGRect?, topInset: CGFloat, menuBarHeight: CGFloat) {
        self.screen = screen
        barHeight = max(topInset, menuBarHeight, 24)
        if let left, let right, topInset > 0, right.minX > left.maxX {
            notch = CGRect(x: left.maxX, y: screen.maxY - topInset, width: right.minX - left.maxX, height: topInset)
        } else {
            notch = nil
        }
    }

    private var center: CGFloat { notch?.midX ?? screen.midX }

    /// Des ailes de même largeur : l'encoche reste au milieu, comme si elle s'étirait.
    public func compact(wing: CGFloat) -> CGRect {
        guard let notch else { return pill(width: 2 * wing + 24, height: barHeight - 2) }
        let free = min(notch.minX - screen.minX, screen.maxX - notch.maxX)
        let wing = max(0, min(wing, free))
        return CGRect(x: notch.minX - wing, y: notch.minY, width: notch.width + 2 * wing, height: notch.height)
    }

    /// `content` : la place utile sous l'encoche, que rien ne doit masquer.
    public func expanded(content: CGSize) -> CGRect {
        guard let notch else { return pill(width: content.width, height: content.height) }
        let width = min(max(content.width, notch.width), screen.width)
        let height = notch.height + content.height
        let x = min(max(center - width / 2, screen.minX), screen.maxX - width)
        return CGRect(x: x, y: screen.maxY - height, width: width, height: height)
    }

    /// Sans encoche, une pastille détachée du bord.
    private func pill(width: CGFloat, height: CGFloat) -> CGRect {
        CGRect(x: center - width / 2, y: screen.maxY - 1 - height, width: width, height: height)
    }
}
