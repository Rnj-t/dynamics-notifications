import AppKit
import Noyau
import SwiftUI

/// Les éléments communs aux fenêtres de connexion, de mise à jour et de désinstallation.
struct Header: View {
    let source: NoticeSource?
    let title: String, text: String
    init(_ source: NoticeSource?, _ title: String, _ text: String) { (self.source, self.title, self.text) = (source, title, text) }

    var body: some View {
        HStack(spacing: 16) {
            if let source { SourceIcon(source: source, size: 56) } else { Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64).padding(-4).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text(text).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct Card<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(scheme == .dark ? Color.white.opacity(0.07) : .white, in: .rect(cornerRadius: 12))
    }
}

struct Row<Icon: View, Trailing: View>: View {
    let icon: Icon
    let title: String, text: String?
    let trailing: Trailing

    init(icon: Icon, _ title: String, _ text: String?, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        (self.icon, self.title, self.text, self.trailing) = (icon, title, text, trailing())
    }

    var body: some View {
        HStack(spacing: 12) {
            icon.frame(minWidth: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).lineLimit(1).truncationMode(.middle)
                if let text { Text(text).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing.controlSize(.large).buttonBorderShape(.capsule)
        }
        .padding(.vertical, 9)
        .frame(minHeight: 44)
    }
}

struct Footer<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        HStack(spacing: 10) { content }.controlSize(.large).buttonBorderShape(.capsule).frame(maxWidth: .infinity, alignment: .trailing)
    }
}

struct Note: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }
    var body: some View { Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}

@MainActor
enum Mark {
    static var ok: some View { symbol("checkmark.circle.fill", .green).accessibilityLabel("Fait") }
    static var warning: some View { symbol("exclamationmark.circle.fill", .orange).accessibilityLabel("Attention") }
    static var eye: some View { symbol("eye").accessibilityHidden(true) }
    static var lock: some View { symbol("lock").accessibilityHidden(true) }
    static var folder: some View { symbol("folder", .blue).accessibilityHidden(true) }
    static func symbol(_ name: String, _ color: Color = .secondary) -> some View { Image(systemName: name).font(.system(size: 17)).foregroundStyle(color) }
    static func number(_ value: Int) -> some View {
        Text("\(value)").font(.system(size: 12, weight: .bold)).foregroundStyle(.white).frame(width: 22, height: 22).background(.tint, in: .circle)
    }
}

extension Button {
    func main() -> some View { buttonStyle(.borderedProminent) }
}

extension View {
    func cardWindowLayout() -> some View {
        font(.body)
            .padding(EdgeInsets(top: 4, leading: 26, bottom: 24, trailing: 26))
            .frame(width: 488, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Une fenêtre sans titre visible, dont la hauteur suit le contenu.
final class CardWindow: NSWindow {
    init(title: String, _ content: some View) {
        super.init(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: content.onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] in self?.resize($0) })
        // À mesurer d'abord : sans ces options, la vue n'annonce plus sa taille, et la fenêtre serait mal centrée.
        let size = host.fittingSize
        host.sizingOptions = []
        contentView = host
        setContentSize(size)
        self.title = title
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        // macOS 27 donne aux fenêtres un fond blanc, où les cartes blanches disparaîtraient.
        backgroundColor = NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .windowBackgroundColor : NSColor(white: 0.957, alpha: 1) }
        isReleasedWhenClosed = false
        center()
    }

    func show() {
        NSApp.activate()
        makeKeyAndOrderFront(nil)
        // macOS peut laisser le Finder ou le navigateur devant : la fenêtre passe au moins au-dessus.
        orderFrontRegardless()
    }

    /// Le haut de la fenêtre ne bouge pas d'une étape à l'autre.
    private func resize(_ size: CGSize) {
        guard size.height > 0 else { return }
        var new = frameRect(forContentRect: CGRect(origin: .zero, size: size))
        new.origin = CGPoint(x: frame.minX, y: frame.maxY - new.height)
        if new != frame { setFrame(new, display: true, animate: false) }
    }
}
