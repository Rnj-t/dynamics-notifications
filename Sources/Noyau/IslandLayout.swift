#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Où dessiner autour de l'encoche. Coordonnées de macOS : l'origine est en bas à gauche de l'écran.
public struct IslandLayout: Equatable, Sendable {
    /// Les cotes des maquettes, en points.
    public enum Metric {
        // Autour de l'encoche.
        public static let width: CGFloat = 360
        /// La marge des Live Activities d'Apple : https://developer.apple.com/design/human-interface-guidelines/live-activities
        public static let margin: CGFloat = 14
        public static let row: CGFloat = 44
        /// Un filet passe au milieu.
        public static let spacing: CGFloat = 22
        /// Entre le bas de l'encoche et la première ligne.
        public static let underNotch: CGFloat = 4
        /// De quoi écrire « Messages » à côté de l'encoche.
        public static let header: CGFloat = 90
        /// De quoi écrire l'expéditeur d'un côté de l'encoche et le code de l'autre.
        static let wing: CGFloat = 125, wideWing: CGFloat = 139
        /// De quoi montrer l'icône d'un côté et la coche de l'autre.
        static let smallWing: CGFloat = 42

        // Les gouttes, sous la barre des menus.
        public static let drop = CGSize(width: 304, height: 60)
        public static let dropSpacing: CGFloat = 8
        public static let alertWidth: CGFloat = 360
        public static let smallDrop = CGSize(width: 194, height: 36)
        /// La place de « +1 », puis celle d'un code long.
        public static let count: CGFloat = 26, longCode: CGFloat = 40
        static let gap: CGFloat = 12
    }

    public let screen: CGRect
    /// `nil` sur un écran sans encoche.
    public let notch: CGRect?
    /// La hauteur de la barre des menus : zéro si elle se masque.
    public let menuBar: CGFloat

    /// `left` et `right` : les zones libres de part et d'autre de l'encoche (`NSScreen.auxiliaryTopLeftArea` et `auxiliaryTopRightArea`).
    public init(screen: CGRect, left: CGRect?, right: CGRect?, topInset: CGFloat, menuBar: CGFloat = 0) {
        self.screen = screen
        self.menuBar = max(menuBar, topInset)
        if let left, let right, topInset > 0, right.minX > left.maxX {
            notch = CGRect(x: left.maxX, y: screen.maxY - topInset, width: right.minX - left.maxX, height: topInset)
        } else {
            notch = nil
        }
    }

    /// Vrai si le dessin prolonge l'encoche. Sinon, ce sont des gouttes sous la barre des menus.
    public func isAttached(_ style: IslandStyle) -> Bool { notch != nil && style == .dark }

    public func frame(_ phase: Island.Phase, _ style: IslandStyle) -> CGRect {
        guard let notch, isAttached(style) else { return dropsFrame(phase) }
        func around(_ wing: CGFloat) -> CGRect {
            // Des ailes de même largeur : l'encoche reste au milieu, comme si elle s'étirait.
            let wing = max(0, min(wing, notch.minX - screen.minX, screen.maxX - notch.maxX))
            return notch.insetBy(dx: -wing, dy: 0)
        }
        func panel(rows: Int) -> CGRect {
            let content = CGFloat(rows) * Metric.row + CGFloat(rows - 1) * Metric.spacing + Metric.margin
            return top(CGSize(width: max(Metric.width, notch.width + 2 * Metric.header), height: notch.height + Metric.underNotch + content), below: 0)
        }
        switch phase {
        case .idle: return notch
        case .compact(let notices, _): return around(notices.first?.code.isLong == true ? Metric.wideWing : Metric.wing)
        case .returning(let notice): return around(notice.code.isLong ? Metric.wideWing : Metric.wing)
        case .checked: return around(Metric.smallWing)
        case .expanded(let notices, _): return panel(rows: notices.count)
        case .alert: return panel(rows: 1)
        }
    }

    /// De quoi tout dessiner : trois codes ouverts, ou un code long en petit.
    public func largest(_ style: IslandStyle) -> CGRect {
        let notices = (0..<Island.maximum).map {
            CodeNotice(id: "\($0)", code: DetectedCode(value: "00000000"), sender: "", source: .gmail, receivedAt: .distantPast)
        }
        return [.expanded(notices, mark: nil), .compact(notices, isCopied: false), .alert(.gmail)].map { frame($0, style) }.reduce(.null) { $0.union($1) }
    }

    private func dropsFrame(_ phase: Island.Phase) -> CGRect {
        let size: CGSize = switch phase {
        case .idle, .returning, .checked: CGSize(width: Metric.smallDrop.width, height: 0)
        case .compact(let notices, _):
            CGSize(width: Metric.smallDrop.width + (notices.count > 1 ? Metric.count : 0) + (notices.first?.code.isLong == true ? Metric.longCode : 0), height: Metric.smallDrop.height)
        case .expanded(let notices, _):
            CGSize(width: Metric.drop.width, height: CGFloat(notices.count) * Metric.drop.height + CGFloat(notices.count - 1) * Metric.dropSpacing)
        case .alert: CGSize(width: Metric.alertWidth, height: Metric.drop.height)
        }
        return top(size, below: menuBar + Metric.gap)
    }

    /// Centré sur l'encoche, sans sortir de l'écran.
    private func top(_ size: CGSize, below distance: CGFloat) -> CGRect {
        let width = min(size.width, screen.width)
        let x = min(max((notch?.midX ?? screen.midX) - width / 2, screen.minX), screen.maxX - width)
        return CGRect(x: x, y: screen.maxY - distance - size.height, width: width, height: size.height)
    }
}
