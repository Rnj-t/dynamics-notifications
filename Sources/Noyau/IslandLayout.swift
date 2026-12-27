#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Où dessiner autour de l'encoche. Coordonnées de macOS : l'origine est en bas à gauche de l'écran.
public struct IslandLayout: Equatable, Sendable {
    public enum Form: Equatable, Sendable {
        case hidden, compact
        /// Le panneau, avec une ligne par code.
        case open(rows: Int)
    }

    /// Les cotes de la maquette, en points.
    public enum Metric {
        public static let width: CGFloat = 360
        /// La marge des Live Activities d'Apple : https://developer.apple.com/design/human-interface-guidelines/live-activities
        public static let margin: CGFloat = 14
        public static let row: CGFloat = 48
        public static let spacing: CGFloat = 10
        /// Entre le bas de l'encoche et la première ligne.
        public static let underNotch: CGFloat = 4
        /// De quoi montrer l'icône d'un côté de l'encoche et le code de l'autre.
        public static let wing: CGFloat = 76
        /// De quoi écrire « Messages » d'un côté de l'encoche et la durée de l'autre.
        static let header: CGFloat = 90
        static let pill = CGSize(width: 148, height: 32)
        /// Entre le bord de l'écran, ou l'encoche, et un panneau détaché.
        static let gap: CGFloat = 6
    }

    public let screen: CGRect
    /// `nil` sur un écran sans encoche.
    public let notch: CGRect?

    /// `left` et `right` : les zones libres de part et d'autre de l'encoche (`NSScreen.auxiliaryTopLeftArea` et `auxiliaryTopRightArea`).
    public init(screen: CGRect, left: CGRect?, right: CGRect?, topInset: CGFloat) {
        self.screen = screen
        if let left, let right, topInset > 0, right.minX > left.maxX {
            notch = CGRect(x: left.maxX, y: screen.maxY - topInset, width: right.minX - left.maxX, height: topInset)
        } else {
            notch = nil
        }
    }

    /// Vrai si le panneau prolonge l'encoche. Sinon, il en est détaché.
    public func isAttached(_ form: Form, _ style: IslandStyle) -> Bool {
        guard notch != nil else { return false }
        if case .open = form { return style == .dark }
        return true
    }

    public func frame(_ form: Form, _ style: IslandStyle) -> CGRect {
        switch form {
        case .hidden:
            return notch ?? top(CGSize(width: Metric.pill.width, height: 0), below: Metric.gap)
        case .compact:
            guard let notch else { return top(Metric.pill, below: Metric.gap) }
            // Des ailes de même largeur : l'encoche reste au milieu, comme si elle s'étirait.
            let wing = max(0, min(Metric.wing, notch.minX - screen.minX, screen.maxX - notch.maxX))
            return top(CGSize(width: notch.width + 2 * wing, height: notch.height), below: 0)
        case .open(let rows):
            let rows = CGFloat(max(1, rows))
            let content = rows * Metric.row + (rows - 1) * Metric.spacing + Metric.margin
            guard let notch else { return top(CGSize(width: Metric.width, height: Metric.margin + content), below: Metric.gap) }
            guard style == .dark else {
                return top(CGSize(width: Metric.width, height: Metric.margin + content), below: notch.height + Metric.gap)
            }
            return top(CGSize(width: max(Metric.width, notch.width + 2 * Metric.header), height: notch.height + Metric.underNotch + content), below: 0)
        }
    }

    /// Centré sur l'encoche, sans sortir de l'écran.
    private func top(_ size: CGSize, below distance: CGFloat) -> CGRect {
        let width = min(size.width, screen.width)
        let x = min(max((notch?.midX ?? screen.midX) - width / 2, screen.minX), screen.maxX - width)
        return CGRect(x: x, y: screen.maxY - distance - size.height, width: width, height: size.height)
    }
}
