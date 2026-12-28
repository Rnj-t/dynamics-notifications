import AppKit
import Noyau
import SwiftUI

/// Les étapes d'une mise à jour. La fenêtre ne s'ouvre qu'à la demande.
struct UpdateView: View {
    @ObservedObject var updater: Updater
    @ObservedObject var settings: Settings
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Header(nil, updater.state.title, updater.state.message(showsCode: updater.showsCode, automatic: settings.updatesAutomatically, current: Updater.label))
            if updater.state.showsSteps { steps } else { choice }
            if showsNews { news }
            HStack(spacing: 10) {
                Text("Version installée : \(Updater.label)").font(.subheadline).foregroundStyle(.secondary).fixedSize()
                Footer { buttons }
            }
            .frame(minHeight: 28)
        }
        .cardWindowLayout()
    }

    private var choice: some View {
        Card {
            Toggle(isOn: $settings.updatesAutomatically) {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Installer les mises à jour automatiquement")
                        Text("Jamais pendant qu’un code est affiché.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
            }
            .toggleStyle(.switch).padding(.vertical, 9)
        }
    }

    private var steps: some View {
        Card {
            ForEach(UpdateStep.allCases, id: \.self) { step in
                if step != .search { Divider() }
                VStack(spacing: 0) {
                    Row(icon: icon(step), step.label, nil) {
                        Text(info(step)).monospacedDigit().foregroundStyle(updater.state.status(of: step) == .failed ? .red : .secondary)
                    }
                    if case .downloading = updater.state, step == .download {
                        ProgressView(value: updater.state.fraction).progressViewStyle(.linear).padding(.bottom, 10).accessibilityLabel("Téléchargement")
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private func icon(_ step: UpdateStep) -> some View {
        switch updater.state.status(of: step) {
        case .done: Mark.ok
        case .running: ProgressView().controlSize(.small)
        case .waiting: Mark.symbol("\(step.rawValue + 1).circle").accessibilityHidden(true)
        case .failed: Mark.symbol("xmark.circle.fill", .red).accessibilityHidden(true)
        }
    }

    private func info(_ step: UpdateStep) -> String {
        switch updater.state.status(of: step) {
        case .done: "Terminé"
        case .failed: "Échec"
        case .running: updater.state.amount ?? "En cours"
        case .waiting: updater.state.step == step ? "À faire" : "À venir"
        }
    }

    private var showsNews: Bool {
        switch updater.state {
        case .downloading, .verifying, .ready, .restarting, .installed: !updater.news.isEmpty
        default: false
        }
    }

    private var news: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Nouveautés").fontWeight(.semibold)
            ForEach(updater.news, id: \.self) { line in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("•").accessibilityHidden(true)
                    Text(line).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 2)
    }

    @ViewBuilder private var buttons: some View {
        switch updater.state {
        case .idle, .upToDate: Button("Rechercher") { updater.check() }
        case .ready:
            Button("Plus tard") {
                updater.postpone()
                close()
            }
            Button("Redémarrer l’app") { updater.installNow() }.main().disabled(updater.showsCode)
        case .installed: Button("Terminé", action: close).main()
        case .failed: Button("Réessayer") { updater.check() }.main()
        case .rolledBack: Button("Fermer", action: close)
        case .searching, .downloading, .verifying, .restarting: EmptyView()
        }
    }
}

private extension UpdateState {
    /// « 1,1 Mo sur 2,2 Mo ».
    var amount: String? {
        guard case .downloading(_, let received, let total) = self else { return nil }
        func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file).locale(Locale(identifier: "fr_FR"))) }
        return total > 0 ? "\(size(received)) sur \(size(total))" : size(received)
    }
}

@MainActor
final class UpdateWindow: NSObject, NSWindowDelegate {
    private let updater: Updater
    private let settings: Settings
    private var window: CardWindow?

    init(updater: Updater, settings: Settings) { (self.updater, self.settings) = (updater, settings) }

    func show() {
        if window == nil {
            let new = CardWindow(title: "Mise à jour", UpdateView(updater: updater, settings: settings) { [weak self] in self?.window?.close() })
            new.delegate = self
            window = new
        }
        window?.show()
    }

    func windowWillClose(_ notification: Notification) { updater.windowClosed() }
}
