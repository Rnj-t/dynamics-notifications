#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Testing
@testable import Noyau

@Suite struct DetectionTests {
    @Test(arguments: [
        ("Votre code de vérification est 482913. Il expire dans 10 minutes.", "482913"),
        ("Your verification code is: 482 913", "482913"),
        ("G-482913 is your Google verification code.", "482913"),
        ("482913 est votre code de connexion Doctolib.", "482913"),
        ("Bonjour,\n\nVoici ton code à usage unique :\n\n  4821  \n\nNe le partage pas.\n© 2026 Exemple SAS, 75011 Paris", "4821"),
        ("Paiement de 1234 € chez EXEMPLE. Code : 567890. Ne le donnez à personne.", "567890"),
        ("Carte se terminant par 4417 : votre code est 902144", "902144"),
        ("Ihr Bestätigungscode lautet 73920418", "73920418"),
        ("Your login code: ABC-123", "ABC-123"),
        ("Votre code est X7K2P9", "X7K2P9"),
        ("Code 482913. STOP au 36179", "482913"),
        ("Votre code : 2026", "2026"),
        ("Votre code\u{A0}:\u{A0}482\u{202F}913", "482913"),
        ("Ton code est 48291. Lien : https://exemple.fr/code/999999", "48291"),
        ("Si tu n'as pas demandé ce code, appelle le 01 23 45 67 89. Code : 118822", "118822"),
    ])
    func trouve(message: String, expected: String) {
        #expect(CodeDetector.detect(in: message)?.value == expected)
    }

    @Test(arguments: [
        "On se voit à 1830 devant le 4500 ?",
        "Votre commande 48291377 est expédiée.",
        "Profitez de -20 % avec le code promo ETE2026 !",
        "Use promo code SAVE2026 at checkout",
        "Code postal 75011, 3e étage",
        "Le code de la porte a changé, je t'appelle au 06 12 34 56 78",
        "Your code review for order 482913 is ready",
        "Virement de 1 234 567 € reçu, code en pièce jointe",
        "Lis https://exemple.fr/code/482913",
        "Nouveau code de conduite, version du 12/03/2026",
        "Merci ! © 2026 Exemple. Un code vous sera envoyé.",
        "",
    ])
    func ignore(message: String) {
        #expect(CodeDetector.detect(in: message)?.value == nil)
    }

    @Test func codeLieAUnSite() {
        let code = CodeDetector.detect(in: "Votre code Exemple est 482913.\n\n@Exemple.fr #482913")
        #expect(code?.value == "482913")
        #expect(code?.domain == "exemple.fr")
    }

    @Test func duree() {
        #expect(CodeDetector.detect(in: "Code : 482913, valable 5 min")?.validMinutes == 5)
        #expect(CodeDetector.detect(in: "Code : 482913")?.validMinutes == nil)
    }

    @Test func affichage() {
        #expect(DetectedCode(value: "482913").display == "482 913")
        #expect(DetectedCode(value: "48291377").display == "4829 1377")
        #expect(DetectedCode(value: "4821").display == "4821")
        #expect(DetectedCode(value: "ABC123").display == "ABC123")
    }

    @Test func jamaisDansLeJournal() {
        let notice = sample("a")
        var written = "\(notice) \(notice.code) \(String(reflecting: notice))"
        dump(notice, to: &written)
        #expect(!written.contains("482913"))
    }

    @Test func longMessage() {
        let start = Date()
        _ = CodeDetector.detect(in: String(repeating: "code 1234 5678 commande 99 ", count: 50_000))
        #expect(Date().timeIntervalSince(start) < 5)
    }
}

@Suite struct MessagesTests {
    /// Une archive comme celles de Messages, reconstituée : l'en-tête, la classe, la longueur, le texte, puis la suite.
    private func archive(_ text: String, length: [UInt8]? = nil) -> Data {
        let utf8 = Array(text.utf8)
        let size: [UInt8] = length ?? (utf8.count < 0x80 ? [UInt8(utf8.count)] : [0x81, UInt8(utf8.count & 0xFF), UInt8(utf8.count >> 8)])
        var bytes: [UInt8] = [0x04, 0x0B]
        bytes += Array("streamtyped".utf8) + [0x81, 0xE8, 0x03, 0x84, 0x01, 0x40, 0x84, 0x84, 0x84, 0x12]
        bytes += Array("NSAttributedString".utf8) + [0x00, 0x84, 0x84, 0x08]
        bytes += Array("NSObject".utf8) + [0x00, 0x85, 0x92, 0x84, 0x84, 0x84, 0x08]
        bytes += Array("NSString".utf8) + [0x01, 0x94, 0x84, 0x01, 0x2B]
        bytes += size
        bytes += utf8
        bytes += [0x86, 0x84, 0x02, 0x69, 0x49]
        return Data(bytes)
    }

    @Test func archives() {
        #expect(MessageRecord.text(plain: nil, attributedBody: archive("Code : 482913 é")) == "Code : 482913 é")
        let long = String(repeating: "Très long. ", count: 60)
        #expect(MessageRecord.text(plain: "", attributedBody: archive(long)) == long)
        #expect(MessageRecord.text(plain: "Texte simple", attributedBody: archive("Autre")) == "Texte simple")
    }

    @Test func archivesAbimees() {
        #expect(MessageRecord.text(plain: nil, attributedBody: nil) == nil)
        #expect(MessageRecord.text(archived: Data()) == nil)
        #expect(MessageRecord.text(archived: Data("streamtyped".utf8)) == nil)
        #expect(MessageRecord.text(archived: archive("court", length: [0x7F])) == nil)
        #expect(MessageRecord.text(archived: archive("court", length: [0x82, 0xFF, 0xFF, 0xFF, 0xFF])) == nil)
        let whole = archive("Code : 482913")
        for size in 0..<whole.count { _ = MessageRecord.text(archived: whole.prefix(size)) }
        // Une tranche de Data ne commence pas à zéro.
        #expect(MessageRecord.text(archived: (Data([1, 2]) + whole).dropFirst(2)) == "Code : 482913")
    }

    @Test func dates() {
        #expect(MessageRecord.date(700_000_000_000_000_000) == Date(timeIntervalSinceReferenceDate: 700_000_000))
        #expect(MessageRecord.date(400_000_000) == Date(timeIntervalSinceReferenceDate: 400_000_000))
    }
}

private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
private func sample(_ id: String, _ value: String = "482913", at offset: TimeInterval = 0, minutes: Int? = nil) -> CodeNotice {
    CodeNotice(id: id, code: DetectedCode(value: value, validMinutes: minutes), sender: "Exemple", source: .messages, receivedAt: t0 + offset)
}

@Suite struct IslandTests {
    @Test func parcours() {
        var island = Island()
        #expect(island.phase == .idle)
        #expect(island.nextChange == nil)
        let shown = island.receive(sample("a"), now: t0)
        #expect(shown)
        #expect(island.phase == .expanded([sample("a")]))
        #expect(island.nextChange == t0 + 6)
        island.advance(to: t0 + 6)
        #expect(island.phase == .compact(sample("a")))
        #expect(island.nextChange == t0 + 600)
        let copied = island.copy(id: "a", now: t0 + 10)
        #expect(copied?.code.value == "482913")
        #expect(island.phase == .copied(sample("a")))
        island.advance(to: t0 + 12)
        #expect(island.phase == .idle)
        let again = island.receive(sample("a"), now: t0 + 13)
        #expect(!again, "un code copié ne revient pas")
    }

    @Test func expiration() {
        var island = Island()
        island.receive(sample("a", minutes: 1), now: t0)
        island.advance(to: t0 + 60)
        #expect(island.phase == .idle)
        let old = island.receive(sample("b", at: -3600), now: t0)
        #expect(!old, "un vieux message, au réveil du Mac")
    }

    @Test func survol() {
        var island = Island()
        island.receive(sample("a"), now: t0)
        island.hover(true, now: t0 + 1)
        island.advance(to: t0 + 60)
        #expect(island.phase == .expanded([sample("a")]), "reste ouvert sous le pointeur")
        island.hover(false, now: t0 + 60)
        island.advance(to: t0 + 61)
        #expect(island.phase == .compact(sample("a")))
        island.hover(true, now: t0 + 70)
        #expect(island.phase == .expanded([sample("a")]))
    }

    @Test func survolDUneEncocheVide() {
        var island = Island()
        island.hover(true, now: t0)
        #expect(island.phase == .idle)
    }

    @Test func plusieurs() {
        var island = Island()
        for (index, value) in ["111111", "222222", "333333", "444444"].enumerated() {
            island.receive(sample("\(index)", value, at: Double(index)), now: t0 + Double(index))
        }
        #expect(island.notices.map(\.id) == ["3", "2", "1"])
        island.receive(sample("renvoi", "444444", at: 5), now: t0 + 5)
        #expect(island.notices.map(\.id) == ["renvoi", "2", "1"])
        island.dismiss(id: "renvoi")
        #expect(island.notices.map(\.id) == ["2", "1"])
    }

    @Test func copieAutomatique() {
        var island = Island()
        island.receive(sample("a"), now: t0)
        island.confirm(id: "a")
        #expect(island.confirmedID == "a")
        #expect(island.phase == .expanded([sample("a")]), "le code reste affiché")
        island.advance(to: t0 + 6)
        #expect(island.phase == .compact(sample("a")))
        island.hover(true, now: t0 + 20)
        #expect(island.confirmedID == nil, "au survol, on peut le recopier")
    }

    @Test func deuxCodesCopiesSeuls() {
        var island = Island()
        island.receive(sample("a", "111111"), now: t0)
        island.confirm(id: "a")
        island.receive(sample("b", "222222"), now: t0 + 1)
        #expect(island.confirmedID == nil)
        island.confirm(id: "b")
        #expect(island.confirmedID == "b", "le dernier reçu")
        island.confirm(id: "inconnu")
        #expect(island.confirmedID == "b")
    }

    @Test func sourceCoupee() {
        var island = Island()
        island.warn(.gmail, now: t0)
        #expect(island.phase == .alert(.gmail))
        #expect(island.nextChange == t0 + 6)
        island.receive(sample("a"), now: t0 + 1)
        #expect(island.phase == .expanded([sample("a")]), "un code passe avant l'alerte")
        island.advance(to: t0 + 7)
        #expect(island.phase == .compact(sample("a")))
        #expect(island.nextChange == t0 + 600, "l'alerte ne revient pas")
    }

    @Test func alerteSousLePointeur() {
        var island = Island()
        island.warn(.messages, now: t0)
        island.hover(true, now: t0 + 1)
        island.advance(to: t0 + 60)
        #expect(island.phase == .alert(.messages))
        #expect(island.nextChange == nil)
        island.hover(false, now: t0 + 60)
        island.advance(to: t0 + 61)
        #expect(island.phase == .idle)
    }
}

@Suite struct DisplayTests {
    private let air = ConnectedScreen(id: "air", hasNotch: true, isMain: true)
    private let desk = ConnectedScreen(id: "bureau", hasNotch: false, isMain: false)

    @Test func parDefaut() {
        let prefs = DisplayPreferences()
        #expect(prefs.targets(among: [air, desk], pointer: nil) == ["air", "bureau"])
        #expect(prefs.style(air) == .dark)
        #expect(prefs.style(desk) == .glass)
    }

    @Test func ecranChoisi() {
        let prefs = DisplayPreferences(choices: ["air": .init(isOn: false), "bureau": .init(style: .dark)])
        #expect(prefs.targets(among: [air, desk], pointer: "air") == ["bureau"])
        #expect(prefs.style(desk) == .dark)
        #expect(prefs.targets(among: [air], pointer: nil) == ["air"], "l'écran choisi est débranché : l'écran principal prend le relais")
        #expect(prefs.targets(among: [], pointer: nil).isEmpty, "Mac fermé")
    }

    @Test func ecranDuPointeur() {
        let prefs = DisplayPreferences(followsPointer: true, choices: ["bureau": .init(isOn: false)])
        #expect(prefs.targets(among: [air, desk], pointer: "bureau") == ["bureau"])
        #expect(prefs.targets(among: [air, desk], pointer: nil) == ["air"])
    }
}

@Suite struct LayoutTests {
    private let screen = CGRect(x: 0, y: 0, width: 1470, height: 956)
    private func notched(_ screen: CGRect) -> IslandLayout {
        IslandLayout(screen: screen, left: CGRect(x: screen.minX, y: screen.maxY - 32, width: 645, height: 32),
                     right: CGRect(x: screen.minX + 825, y: screen.maxY - 32, width: 645, height: 32), topInset: 32)
    }

    @Test func encoche() {
        let layout = notched(screen)
        #expect(layout.notch == CGRect(x: 645, y: 924, width: 180, height: 32))
        #expect(layout.frame(.hidden, .dark) == layout.notch)
        #expect(layout.frame(.compact, .dark) == CGRect(x: 569, y: 924, width: 332, height: 32))
        #expect(layout.frame(.open(rows: 1), .dark) == CGRect(x: 555, y: 858, width: 360, height: 98))
        #expect(layout.frame(.open(rows: 2), .dark).height == 156)
        #expect(layout.isAttached(.open(rows: 1), .dark))
    }

    @Test func encocheEnVerre() {
        let layout = notched(screen)
        let open = layout.frame(.open(rows: 1), .glass)
        #expect(open.size == CGSize(width: 360, height: 76))
        #expect(open.maxY == 918, "sous l'encoche, qui ne doit rien masquer")
        #expect(!layout.isAttached(.open(rows: 1), .glass))
        #expect(layout.isAttached(.compact, .glass))
    }

    @Test func grandeEncoche() {
        // En « Texte plus grand », l'encoche occupe plus de points : la durée doit rester lisible à côté.
        let layout = IslandLayout(screen: CGRect(x: 0, y: 0, width: 1024, height: 665), left: CGRect(x: 0, y: 627, width: 390, height: 38),
                                  right: CGRect(x: 634, y: 627, width: 390, height: 38), topInset: 38)
        #expect(layout.frame(.open(rows: 1), .dark).width == 424)
    }

    @Test func deuxiemeEcranAGauche() {
        let layout = notched(screen.offsetBy(dx: -1470, dy: 200))
        #expect(layout.frame(.open(rows: 1), .dark).midX == -735)
        #expect(layout.frame(.open(rows: 1), .dark).maxY == 1156)
    }

    @Test func sansEncoche() {
        let layout = IslandLayout(screen: CGRect(x: 0, y: 0, width: 1920, height: 1080), left: nil, right: nil, topInset: 0)
        #expect(layout.notch == nil)
        for style in IslandStyle.allCases {
            #expect(layout.frame(.open(rows: 1), style) == CGRect(x: 780, y: 998, width: 360, height: 76))
            #expect(layout.frame(.compact, style) == CGRect(x: 886, y: 1042, width: 148, height: 32))
        }
    }
}

@Suite struct UpdateTests {
    func answer(tag: String = "v1.0-57", name: String = "Dynamic-Notifications.zip", digest: String? = "sha256:" + String(repeating: "AB", count: 32),
                url: String = "https://github.com/a/b/Dynamic-Notifications.zip", more: String = "") -> Data {
        let digest = digest.map { "\"\($0)\"" } ?? "null"
        return Data("{\"tag_name\":\"\(tag)\",\"assets\":[{\"name\":\"\(name)\",\"browser_download_url\":\"\(url)\",\"digest\":\(digest)}]\(more)}".utf8)
    }

    @Test func release() throws {
        let release = try #require(Release(answer: answer()))
        #expect(release.version == "1.0" && release.build == 57)
        #expect(release.sha256 == String(repeating: "ab", count: 32))
        #expect(release.isUseful(current: 56, refused: nil))
        #expect(!release.isUseful(current: 57, refused: nil))
        #expect(!release.isUseful(current: 58, refused: nil))
        #expect(!release.isUseful(current: 56, refused: 57))
        #expect(release.isUseful(current: 55, refused: 56))
        #expect(release.size == 0 && release.news.isEmpty)
        let body = "- Première nouveauté.\\n- Deuxième.\\n\\nPour installer : télécharge le fichier.\\n- Autre liste"
        let noted = try #require(Release(answer: answer(more: ",\"body\":\"\(body)\"")))
        #expect(noted.news == ["Première nouveauté.", "Deuxième."])
        #expect(noted.label == "1.0 (57)")
    }

    @Test func unusableReleases() {
        #expect(Release(answer: answer(tag: "captures")) == nil)
        #expect(Release(answer: answer(tag: "v1.0")) == nil)
        #expect(Release(answer: answer(name: "Dynamic-Notifications.dmg")) == nil)
        #expect(Release(answer: answer(digest: nil)) == nil)
        #expect(Release(answer: answer(digest: "sha256:abc")) == nil)
        #expect(Release(answer: answer(url: "http://github.com/a")) == nil)
        #expect(Release(answer: answer(url: "http://github.com/a"), allowsFile: true) == nil)
        // Un fichier local n'est accepté que pour les essais.
        #expect(Release(answer: answer(url: "file:///tmp/a.zip")) == nil)
        #expect(Release(answer: answer(url: "file:///tmp/a.zip"), allowsFile: true) != nil)
        #expect(Release(answer: Data("{\"message\":\"Not Found\"}".utf8)) == nil)
    }

    @Test func steps() {
        func all(_ state: UpdateState) -> [UpdateStep.Status] { UpdateStep.allCases.map(state.status) }
        #expect(all(.searching) == [.running, .waiting, .waiting, .waiting])
        let loading = UpdateState.downloading("1.0 (74)", received: 300, total: 1200)
        #expect(all(loading) == [.done, .running, .waiting, .waiting])
        #expect(loading.fraction == 0.25)
        #expect(UpdateState.downloading("1.0 (74)", received: 300, total: 0).fraction == 0)
        #expect(all(.ready("1.0 (74)")) == [.done, .done, .done, .waiting])
        #expect(all(.restarting("1.0 (74)")) == [.done, .done, .done, .running])
        #expect(all(.installed("1.0 (74)")) == [.done, .done, .done, .done])
        #expect(all(.failed(.download, "")) == [.done, .failed, .waiting, .waiting])
        #expect(all(.rolledBack("1.0 (74)")) == [.done, .done, .done, .failed])
        #expect(!UpdateState.upToDate.showsSteps)
        #expect(loading.isBusy && !UpdateState.ready("1.0 (74)").isBusy)
    }

    @Test func messages() {
        func ready(_ showsCode: Bool, _ automatic: Bool) -> String { UpdateState.ready("1.0 (74)").message(showsCode: showsCode, automatic: automatic, current: "1.0 (73)") }
        #expect(ready(true, true) == "Un code est affiché. Elle s’installera quand il aura disparu.")
        #expect(ready(true, false) == "Un code est affiché. Tu pourras l’installer quand il aura disparu.")
        #expect(ready(false, true) == "L’app redémarre en quelques secondes. Tes réglages sont conservés.")
    }

    @Test func outcome() {
        let note = UpdateNote(version: "1.0", build: 74, news: [], asked: true)
        #expect(note.outcome(current: 74, refused: nil) == .installed("1.0 (74)"))
        #expect(note.outcome(current: 73, refused: 74) == .rolledBack("1.0 (74)"))
        #expect(note.outcome(current: 73, refused: 60) == nil)
        #expect(note.outcome(current: 75, refused: nil) == nil)
    }
}
