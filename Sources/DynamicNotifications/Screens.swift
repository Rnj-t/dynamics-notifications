import AppKit
import Noyau

/// Un écran branché, avec de quoi dessiner autour de son encoche.
@MainActor
struct Screen {
    let info: ConnectedScreen
    let name: String
    let frame: CGRect
    let layout: IslandLayout

    static var all: [Screen] {
        NSScreen.screens.enumerated().map { index, screen in
            let layout = layout(of: screen)
            let info = ConnectedScreen(id: identifier(of: screen), hasNotch: layout.notch != nil, isMain: index == 0)
            return Screen(info: info, name: screen.localizedName, frame: screen.frame, layout: layout)
        }
    }

    static var underPointer: String? {
        let pointer = NSEvent.mouseLocation
        return all.first { NSMouseInRect(pointer, $0.frame, false) }?.info.id
    }

    private static func layout(of screen: NSScreen) -> IslandLayout {
        let frame = screen.frame, menuBar = max(0, frame.maxY - screen.visibleFrame.maxY)
        if Demo.hasNotch, screen.auxiliaryTopLeftArea == nil {
            // Les machines de GitHub n'ont pas d'encoche : celle du MacBook Air, pour les captures.
            let width = (frame.width - 180) / 2, y = frame.maxY - 32
            return IslandLayout(screen: frame, left: CGRect(x: frame.minX, y: y, width: width, height: 32),
                                right: CGRect(x: frame.maxX - width, y: y, width: width, height: 32), topInset: 32, menuBar: menuBar)
        }
        return IslandLayout(screen: frame, left: screen.auxiliaryTopLeftArea, right: screen.auxiliaryTopRightArea, topInset: screen.safeAreaInsets.top, menuBar: menuBar)
    }

    /// Le numéro d'un écran change quand on le rebranche. Son UUID, non.
    private static func identifier(of screen: NSScreen) -> String {
        let number = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue(),
              let text = CFUUIDCreateString(nil, uuid) as String? else { return "\(number)" }
        return text
    }
}
