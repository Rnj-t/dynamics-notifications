import AppKit
import Noyau
import SwiftUI

/// Le premier clic compte, même quand une autre app est active.
private final class FirstClickView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Une fenêtre transparente, plus grande que le dessin : c'est le dessin qui s'anime, pas la fenêtre.
private final class IslandPanel: NSPanel {
    let layout: IslandLayout
    let style: IslandStyle

    init(screen: Screen, style: IslandStyle, model: IslandModel) {
        layout = screen.layout
        self.style = style
        let largest = screen.layout.largest(style), shadow: CGFloat = 60
        let frame = CGRect(x: largest.minX - shadow, y: largest.minY - shadow, width: largest.width + 2 * shadow, height: screen.frame.maxY - largest.minY + shadow)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false // Le dessin a la sienne.
        // Au-dessus de la barre des menus.
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        // Autour du dessin, les clics vont à l'app du dessous.
        ignoresMouseEvents = true
        let view = FirstClickView(rootView: IslandView(model: model, layout: screen.layout, style: style, window: frame))
        view.sizingOptions = []
        contentView = view
        setFrame(frame, display: false)
    }

    // Ne jamais prendre le clavier à l'app où l'on va coller le code.
    override var canBecomeKey: Bool { false }
    // macOS repousse sinon les fenêtres sous la barre des menus.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Ouvre un panneau sur chaque écran choisi et suit le pointeur.
@MainActor
final class IslandPanels {
    private let model: IslandModel
    private let settings: Settings
    private var panels: [String: IslandPanel] = [:]
    /// L'écran du pointeur à l'arrivée du code : le panneau ne saute pas ensuite d'un écran à l'autre.
    private var arrivalScreen: String?
    private var monitors: [Any] = []
    private var exitTimer: Timer?
    private var closing: Task<Void, Never>?
    private var isInside = false

    init(model: IslandModel, settings: Settings) {
        self.model = model
        self.settings = settings
        model.onArrival = { [weak self] in
            self?.arrivalScreen = Screen.underPointer
            self?.place()
        }
        model.onChange = { [weak self] in self?.update() }
        settings.onDisplayChange = { [weak self] in self?.place() }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        }
    }

    private func place() {
        let screens = Screen.all
        let targets = settings.display.targets(among: screens.map(\.info), pointer: arrivalScreen)
        var kept: [String: IslandPanel] = [:]
        for screen in screens where targets.contains(screen.info.id) {
            let style = settings.display.style(screen.info)
            if let panel = panels[screen.info.id], panel.layout == screen.layout, panel.style == style {
                kept[screen.info.id] = panel
            } else {
                kept[screen.info.id] = IslandPanel(screen: screen, style: style, model: model)
            }
        }
        for (id, panel) in panels where kept[id] !== panel { panel.close() }
        panels = kept
        update()
    }

    private func update() {
        guard !model.island.isIdle else {
            stopTracking()
            guard closing == nil, panels.values.contains(where: \.isVisible) else { return }
            closing = Task {
                // Le temps que le dessin rentre dans l'encoche.
                try? await Task.sleep(for: .seconds(0.5))
                guard !Task.isCancelled else { return }
                for panel in panels.values { panel.orderOut(nil) }
                closing = nil
            }
            return
        }
        closing?.cancel()
        closing = nil
        for panel in panels.values where !panel.isVisible { panel.orderFrontRegardless() }
        if monitors.isEmpty { startTracking() }
        followPointer()
    }

    // MARK: - Pointeur

    private func startTracking() {
        let global = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            MainActor.assumeIsolated { self?.followPointer() }
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            MainActor.assumeIsolated { self?.followPointer() }
            return event
        }
        monitors = [global, local].compactMap { $0 }
    }

    private func stopTracking() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        exitTimer?.invalidate()
        exitTimer = nil
        guard isInside else { return }
        isInside = false
        model.hover(false)
    }

    private func followPointer() {
        let pointer = NSEvent.mouseLocation
        var inside = false
        for panel in panels.values {
            // Un point de plus : tout en haut de l'écran, le pointeur est juste au bord du dessin.
            let phase = model.island.phase(isAttached: panel.layout.isAttached(panel.style))
            let over = phase != .idle && panel.layout.frame(phase, panel.style).insetBy(dx: -1, dy: -1).contains(pointer)
            panel.ignoresMouseEvents = !over
            inside = inside || over
        }
        guard inside != isInside else { return }
        isInside = inside
        exitTimer?.invalidate()
        exitTimer = nil
        if inside {
            // Au-dessus d'un panneau qui n'est pas actif, macOS ne signale pas toujours les mouvements : vérifier la sortie.
            exitTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.followPointer() }
            }
        }
        model.hover(inside)
    }
}
